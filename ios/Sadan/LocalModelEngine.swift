import Foundation
import MLX
import Combine
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

enum GenerationState: Equatable {
    case idle
    case generating
    case stopping
}

@MainActor
final class SessionLifecycle {
    let session: ChatSession
    private var syncTask: Task<Void, Never>?

    init(session: ChatSession) { self.session = session }

    func synchronizeOnce() async {
        if let syncTask {
            await syncTask.value
            return
        }
        let task = Task { [session] in
            await session.synchronize()
        }
        syncTask = task
        await task.value
    }
}

@MainActor
final class LocalModelEngine: ObservableObject {
    static let modelID = "iktino/Qwen3.5-4B-MLX-4bit-text"

    @Published private(set) var generationState: GenerationState = .idle
    @Published private(set) var modelLoadingStatus: String?
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var isDownloadingModel = false


    private var session: ChatSession?
    private var currentLifecycle: SessionLifecycle?
    private var currentLifecycleGenerationID: UUID?
    private var activeGenerationID: UUID?
    private var stopRequestedGenerationID: UUID?
    private var modelContainer: ModelContainer?
    private var modelLoadTask: Task<ModelContainer, Error>?
    private var hasAllocatedModelResources = false
    private var turnsInSession = 0
    private let maximumTurnsPerSession = 8
    private let maximumGeneratedTokens = 512
    private let maximumKVCacheTokens = 2_048

    func resetSession() {
        let hadSession = session != nil
        session = nil
        turnsInSession = 0
        if hadSession {
            Memory.clearCache()
        }
    }

    /// Releases every strong reference to the text model before an on-device vision model is loaded.
    /// Call only while generation is idle; MLX model weights are resident while the container is retained.
    func releaseModelResources() {
        guard generationState == .idle else { return }
        let hadModelResources = hasAllocatedModelResources || session != nil || currentLifecycle != nil || modelContainer != nil
        session = nil
        currentLifecycle = nil
        currentLifecycleGenerationID = nil
        modelContainer = nil
        modelLoadTask?.cancel()
        modelLoadTask = nil
        hasAllocatedModelResources = false
        turnsInSession = 0
        // Avoid clearing the process-wide MLX cache when no text model was loaded.
        // When resources existed, release their references before returning reusable buffers.
        if hadModelResources {
            Memory.clearCache()
        }
        modelLoadingStatus = nil
        isDownloadingModel = false
        downloadProgress = 0
    }

    func beginGeneration(for generationID: UUID) {
        guard generationState == .idle else { return }
        activeGenerationID = generationID
        stopRequestedGenerationID = nil
        generationState = .generating
    }

    func finishGeneration(for generationID: UUID) {
        guard activeGenerationID == generationID else { return }
        activeGenerationID = nil
        stopRequestedGenerationID = nil
        generationState = .idle
    }

    func requestStop(for generationID: UUID) throws {
        guard activeGenerationID == generationID else { return }
        stopRequestedGenerationID = generationID
        generationState = .stopping

        // Cancel the downloader while there is no session to interrupt. The pinned
        // Hugging Face downloader propagates task cancellation to URLSession downloads.
        if let modelLoadTask {
            modelLoadTask.cancel()
            return
        }

        guard currentLifecycleGenerationID == generationID,
              let lifecycle = currentLifecycle else { return }

        do {
            try lifecycle.session.interrupt()
        } catch {
            stopRequestedGenerationID = nil
            generationState = .generating
            throw error
        }
    }

    func streamReply(
        to prompt: String,
        restoring history: [ChatMessage],
        generationID: UUID,
        onModelReady: @MainActor () -> Void,
        onChunk: @MainActor (String) -> Void
    ) async throws {
        guard activeGenerationID == generationID else { return }
        var lifecycle: SessionLifecycle?

        do {
            if stopRequestedGenerationID == generationID { return }

            if modelContainer == nil {
                modelLoadingStatus = "正在检查本地模型缓存…"
                let configuration = ModelConfiguration(id: Self.modelID)
                startDownloadProgressMonitoring()
                hasAllocatedModelResources = true
                let loadTask = Task<ModelContainer, Error> { [weak self] in
                    guard let self else { throw CancellationError() }
                    return try await self.loadModelContainerWithRecovery(configuration: configuration)
                }
                modelLoadTask = loadTask
                do {
                    // Forward cancellation to the unstructured model-load task as well.
                    // A cancelled generation must not leave a background download running.
                    let loaded = try await withTaskCancellationHandler {
                        try await loadTask.value
                    } onCancel: {
                        loadTask.cancel()
                    }
                    modelLoadTask = nil

                    // Some weight-loading steps may finish after cancellation was requested.
                    // Do not retain a model container produced by a cancelled generation.
                    try Task.checkCancellation()
                    modelContainer = loaded
                    stopDownloadProgressMonitoring(completed: true)
                } catch {
                    modelLoadTask = nil
                    throw error
                }
            } else {
                modelLoadingStatus = "正在准备本地模型…"
            }

            if stopRequestedGenerationID == generationID {
                modelLoadingStatus = nil
                return
            }

            if session == nil, let modelContainer {
                let transcript = history.map { message -> Chat.Message in
                    let role: Chat.Message.Role = message.role == .user ? .user : .assistant
                    return Chat.Message(role: role, content: message.content)
                }
                // Start with the checkpoint's own sampling configuration, then apply
                // Qwen3.5's recommended non-thinking chat settings. This avoids the
                // generic sampler defaults that can make casual conversation feel stiff.
                var generationParameters = modelContainer.defaultGenerateParameters
                generationParameters.maxTokens = maximumGeneratedTokens
                generationParameters.maxKVSize = maximumKVCacheTokens
                generationParameters.temperature = 0.7
                generationParameters.topP = 0.8
                generationParameters.topK = 20
                generationParameters.presencePenalty = 0.5

                session = ChatSession(
                    modelContainer,
                    instructions: SadanCore.modelInstructions,
                    history: transcript,
                    generateParameters: generationParameters,
                    // Keep Qwen3.5 in direct-response mode so its visible answer
                    // doesn't spend the token budget on a hidden reasoning channel.
                    additionalContext: ["enable_thinking": false]
                )
            }

            guard let session else { throw LocalModelError.sessionUnavailable }
            modelLoadingStatus = nil
            onModelReady()

            let generationLifecycle = SessionLifecycle(session: session)
            lifecycle = generationLifecycle
            currentLifecycle = generationLifecycle
            currentLifecycleGenerationID = generationID

            if stopRequestedGenerationID == generationID {
                await releaseLifecycle(generationLifecycle, generationID: generationID)
                return
            }

            for try await chunk in session.streamResponse(to: prompt) {
                if stopRequestedGenerationID == generationID { break }
                onChunk(chunk)
            }

            turnsInSession += 1
            if turnsInSession >= maximumTurnsPerSession {
                self.session = nil
                turnsInSession = 0
                // Drop reusable KV buffers when rotating the bounded chat session.
                Memory.clearCache()
            }
            await releaseLifecycle(generationLifecycle, generationID: generationID)
            lifecycle = nil
        } catch {
            stopDownloadProgressMonitoring(completed: false)
            modelLoadingStatus = nil
            let hadSessionResources = session != nil || lifecycle != nil
            if let activeLifecycle = lifecycle {
                await releaseLifecycle(activeLifecycle, generationID: generationID)
            }
            lifecycle = nil
            session = nil
            turnsInSession = 0
            if modelContainer == nil, hasAllocatedModelResources {
                // A failed first load can leave temporary MLX buffers without
                // producing a ModelContainer. Clear only after releasing references.
                currentLifecycle = nil
                currentLifecycleGenerationID = nil
                hasAllocatedModelResources = false
            }
            if hadSessionResources || modelContainer == nil {
                Memory.clearCache()
            }
            throw error
        }
    }


    /// A missing final RMSNorm tensor after a download timeout usually indicates a stale or
    /// incomplete Hugging Face snapshot. Clear only this model's repository cache and retry once.
    private func loadModelContainerWithRecovery(
        configuration: ModelConfiguration
    ) async throws -> ModelContainer {
        let progressHandlers = LoadProgressHandlers(
            download: { [weak self] progress in
                let fraction = progress.fractionCompleted
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.downloadProgress = min(max(fraction, 0), 0.99)
                    self.modelLoadingStatus = "正在下载模型文件…"
                }
            },
            weights: { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.downloadProgress = 1
                    self.modelLoadingStatus = "模型文件已就绪，正在载入模型权重…"
                }
            }
        )
        do {
            return try await #huggingFaceLoadModelContainer(configuration: configuration, progress: progressHandlers)
        } catch {
            let message = error.localizedDescription
            // Strict MLX loading reports missing checkpoint tensors as:
            // "Key <tensor-name> not found in Qwen35...". The previous
            // recovery only matched the final model.norm tensor, so missing
            // per-layer tensors (for example post_attention_layernorm) escaped
            // recovery even though they indicate the same incomplete snapshot.
            let isMissingQwenWeight =
                message.contains("not found in Qwen35") ||
                message.contains("not found in Qwen3.5") ||
                message.contains("language_model.model.norm.weight")
            guard isMissingQwenWeight else {
                throw error
            }

            modelLoadingStatus = "检测到模型权重文件不完整，正在清理模型缓存并重新下载一次…"
            let cacheDirectory = FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            )[0]
            .appendingPathComponent("huggingface", isDirectory: true)
            .appendingPathComponent("hub", isDirectory: true)
            .appendingPathComponent(
                "models--iktino--Qwen3.5-4B-MLX-4bit-text",
                isDirectory: true
            )

            try await Task.detached(priority: .utility) {
                if FileManager.default.fileExists(atPath: cacheDirectory.path) {
                    try FileManager.default.removeItem(at: cacheDirectory)
                }
            }.value

            try Task.checkCancellation()
            return try await #huggingFaceLoadModelContainer(configuration: configuration, progress: progressHandlers)
        }
    }

    private func startDownloadProgressMonitoring() {
        downloadProgress = 0
        isDownloadingModel = true
        modelLoadingStatus = "正在检查本地模型缓存…"
    }

    private func stopDownloadProgressMonitoring(completed: Bool) {
        isDownloadingModel = false
        downloadProgress = completed ? 1 : 0
    }

    private func releaseLifecycle(_ lifecycle: SessionLifecycle, generationID: UUID) async {
        await lifecycle.synchronizeOnce()
        guard currentLifecycleGenerationID == generationID,
              currentLifecycle === lifecycle else { return }
        currentLifecycle = nil
        currentLifecycleGenerationID = nil
    }
}

enum LocalModelError: LocalizedError {
    case sessionUnavailable
    var errorDescription: String? { "本地模型会话尚未建立，请重试。" }
}
