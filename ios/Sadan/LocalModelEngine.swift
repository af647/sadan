import Foundation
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
    @Published private(set) var downloadProgress: Double?
    @Published private(set) var modelLoadMessage = "本地模型尚未加载"
    @Published private(set) var isLoadingModel = false

    private func publishModelProgress(_ progress: Double?, message: String, active: Bool) {
        var info: [String: Any] = ["message": message, "active": active]
        if let progress { info["progress"] = progress }
        NotificationCenter.default.post(name: .sadanModelProgress, object: nil, userInfo: info)
    }

    private var session: ChatSession?
    private var currentLifecycle: SessionLifecycle?
    private var currentLifecycleGenerationID: UUID?
    private var activeGenerationID: UUID?
    private var stopRequestedGenerationID: UUID?
    private var modelContainer: ModelContainer?
    private var turnsInSession = 0
    private let maximumTurnsPerSession = 8
    private let maximumGeneratedTokens = 1_536
    private let maximumKVCacheTokens = 8_192

    func resetSession() {
        session = nil
        turnsInSession = 0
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

        // During model download there is no lifecycle to interrupt; streamReply consumes the stop request at its next checkpoint.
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
                let configuration = ModelConfiguration(id: Self.modelID)
                isLoadingModel = true
                downloadProgress = nil
                modelLoadMessage = "正在检查本地模型；如果尚未安装，将开始下载。"
                publishModelProgress(nil, message: modelLoadMessage, active: true)

                // The no-progress macro overload silently hides download activity.
                // Use MLX's Progress callback so the UI receives real file/byte progress.
                modelContainer = try await #huggingFaceLoadModelContainer(
                    configuration: configuration
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.isLoadingModel else { return }
                        let fraction = progress.fractionCompleted
                        self.downloadProgress = fraction.isFinite
                            ? min(max(fraction, 0), 1)
                            : nil
                        if progress.totalUnitCount > 0 {
                            self.modelLoadMessage = "正在下载模型 · \(progress.localizedAdditionalDescription)"
                        } else {
                            self.modelLoadMessage = "正在下载模型文件…"
                        }
                    }
                }

                downloadProgress = 1
                modelLoadMessage = "模型文件已就绪，正在加载到内存…"
                publishModelProgress(1, message: modelLoadMessage, active: true)
            }

            if stopRequestedGenerationID == generationID {
                isLoadingModel = false
                modelLoadMessage = "已停止模型准备。"
                publishModelProgress(nil, message: modelLoadMessage, active: false)
                return
            }

            isLoadingModel = false
            downloadProgress = 1
            modelLoadMessage = "本地模型已就绪。"
            publishModelProgress(1, message: modelLoadMessage, active: false)
            onModelReady()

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
            }
            await releaseLifecycle(generationLifecycle, generationID: generationID)
        } catch {
            isLoadingModel = false
            modelLoadMessage = "模型加载失败：\(error.localizedDescription)"
            if let lifecycle {
                await releaseLifecycle(lifecycle, generationID: generationID)
            }
            session = nil
            turnsInSession = 0
            throw error
        }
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

extension Notification.Name {
    static let sadanModelProgress = Notification.Name("SadanModelProgress")
}
