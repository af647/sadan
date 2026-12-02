import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

@MainActor
final class LocalModelEngine {
    static let modelID = "iktino/Qwen3.5-4B-MLX-4bit-text"

    private var session: ChatSession?
    private var modelContainer: ModelContainer?
    private var turnsInSession = 0
    private let maximumTurnsPerSession = 8
    private let maximumGeneratedTokens = 1_536
    private let maximumKVCacheTokens = 8_192

    func resetSession() {
        // Drop conversation state but keep the already-loaded model weights.
        session = nil
        turnsInSession = 0
    }

    func resetAfterInterruptedGeneration() async {
        // MLX ChatSession is single-task-at-a-time. Wait for its cancelled
        // generation and GPU work to finish before releasing the session.
        if let session {
            await session.synchronize()
        }
        self.session = nil
        turnsInSession = 0
    }

    func streamReply(
        to prompt: String,
        restoring history: [ChatMessage],
        onModelReady: @MainActor () -> Void,
        onChunk: @MainActor (String) -> Void
    ) async throws {
        if modelContainer == nil {
            let configuration = ModelConfiguration(id: Self.modelID)
            let loaded = try await #huggingFaceLoadModelContainer(configuration: configuration)
            try Task.checkCancellation()
            modelContainer = loaded
        }

        try Task.checkCancellation()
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
            try Task.checkCancellation()
        }

        guard let session else {
            throw LocalModelError.sessionUnavailable
        }

        for try await chunk in session.streamResponse(to: prompt) {
            try Task.checkCancellation()
            onChunk(chunk)
        }
        try Task.checkCancellation()

        turnsInSession += 1
        if turnsInSession >= maximumTurnsPerSession {
            // Rebuild from the bounded transcript on the next turn so KV cache
            // and conversation context cannot grow without limit.
            self.session = nil
            turnsInSession = 0
        }
    }
}

enum LocalModelError: LocalizedError {
    case sessionUnavailable

    var errorDescription: String? {
        "本地模型会话尚未建立，请重试。"
    }
}
