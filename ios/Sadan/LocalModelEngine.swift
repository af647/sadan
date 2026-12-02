import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

@MainActor
final class SessionLifecycle {
    let session: ChatSession
    private(set) var synchronized = false

    init(session: ChatSession) { self.session = session }

    func synchronizeOnce() async {
        guard !synchronized else { return }
        synchronized = true
        await session.synchronize()
    }
}

@MainActor
final class LocalModelEngine {
    static let modelID = "iktino/Qwen3.5-4B-MLX-4bit-text"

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

    func requestStop(for generationID: UUID) throws {
        if let activeGenerationID, activeGenerationID != generationID { return }
        stopRequestedGenerationID = generationID

        guard activeGenerationID == generationID,
              currentLifecycleGenerationID == generationID,
              let lifecycle = currentLifecycle else { return }

        do {
            try lifecycle.session.interrupt()
        } catch {
            stopRequestedGenerationID = nil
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
        if stopRequestedGenerationID != generationID { stopRequestedGenerationID = nil }
        activeGenerationID = generationID
        defer {
            if activeGenerationID == generationID { activeGenerationID = nil }
            if stopRequestedGenerationID == generationID { stopRequestedGenerationID = nil }
        }
        var lifecycle: SessionLifecycle?

        do {
            if stopRequestedGenerationID == generationID { return }

            if modelContainer == nil {
                let configuration = ModelConfiguration(id: Self.modelID)
                modelContainer = try await #huggingFaceLoadModelContainer(configuration: configuration)
            }

            if stopRequestedGenerationID == generationID { return }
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
                onChunk(chunk)
            }

            turnsInSession += 1
            if turnsInSession >= maximumTurnsPerSession {
                self.session = nil
                turnsInSession = 0
            }
            await releaseLifecycle(generationLifecycle, generationID: generationID)
        } catch {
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
