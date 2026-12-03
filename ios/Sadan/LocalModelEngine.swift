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

    private var downloadProgressTask: Task<Void, Never>?
    private static let estimatedModelDownloadBytes: Int64 = 2_400_000_000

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
    private let maximumGeneratedTokens = 1_536
    private let maximumKVCacheTokens = 8_192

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
        downloadProgressTask?.cancel()
        downloadProgressTask = nil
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
                modelLoadingStatus = "正在连接 Hugging Face，并准备首次下载模型文件（约 2.4 GB）…"
                let configuration = ModelConfiguration(id: Self.modelID)
                startDownloadProgressMonitoring()
                hasAllocatedModelResources = true
                let loadTask = Task<ModelContainer, Error> { [weak self] in
                    guard let self else { throw CancellationError() }
                    return try await self.loadModelContainerWithRecovery(configuration: configuration)
                }
                modelLoadTask = loadTask
                do {
                    let loaded = try await loadTask.value
                    modelLoadTask = nil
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
                session = ChatSession(
                    modelContainer,
                    instructions: SadanCore.modelInstructions,
                    history: transcript,
                    generateParameters: GenerateParameters(
                        maxTokens: maximumGeneratedTokens,
                        maxKVSize: maximumKVCacheTokens
                    )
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
        do {
            return try await #huggingFaceLoadModelContainer(configuration: configuration)
        } catch {
            let message = error.localizedDescription
            guard message.contains("language_model.model.norm.weight") else {
                throw error
            }

            modelLoadingStatus = "检测到模型权重文件不完整，正在修复缓存并重新下载…"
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
            return try await #huggingFaceLoadModelContainer(configuration: configuration)
        }
    }

    private func startDownloadProgressMonitoring() {
        downloadProgressTask?.cancel()
        downloadProgress = 0
        isDownloadingModel = true
        downloadProgressTask = Task { [weak self] in
            while !Task.isCancelled {
                let cacheBytes = await Task.detached(priority: .utility) {
                    huggingFaceModelCacheSize()
                }.value

                guard let self, !Task.isCancelled else { break }
                let fraction = Double(cacheBytes) / Double(Self.estimatedModelDownloadBytes)
                // Cache size is an estimate, not a transport-level byte counter.
                self.downloadProgress = min(max(fraction, 0), 0.99)

                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
        }
    }

    private func stopDownloadProgressMonitoring(completed: Bool) {
        downloadProgressTask?.cancel()
        downloadProgressTask = nil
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

/// Reads the Hugging Face cache on a detached utility task so disk enumeration
/// never blocks the main actor. The byte count is an approximate progress signal.
private func huggingFaceModelCacheSize() -> Int64 {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    // Count only this model's Hugging Face repository cache, not unrelated models.
    let cacheDirectory = caches
        .appendingPathComponent("huggingface", isDirectory: true)
        .appendingPathComponent("hub", isDirectory: true)
        .appendingPathComponent("models--iktino--Qwen3.5-4B-MLX-4bit-text", isDirectory: true)

    guard let enumerator = FileManager.default.enumerator(
        at: cacheDirectory,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants]
    ) else { return 0 }

    var totalBytes: Int64 = 0
    for case let fileURL as URL in enumerator {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let fileSize = values.fileSize else { continue }
        totalBytes += Int64(fileSize)
    }
    return totalBytes
}
