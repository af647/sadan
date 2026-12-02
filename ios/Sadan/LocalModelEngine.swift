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
    @Published private(set) var modelLoadingStatus: String?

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
                modelLoadingStatus = "正在连接 Hugging Face，并准备首次下载模型文件（约 2.4 GB）…"
                let configuration = ModelConfiguration(id: Self.modelID)
                modelContainer = try await #huggingFaceLoadModelContainer(configuration: configuration)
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
            }
            await releaseLifecycle(generationLifecycle, generationID: generationID)
        } catch {
            modelLoadingStatus = nil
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
