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

    func resetSession() {
        session = nil
        modelContainer = nil
    }

    func streamReply(
        to prompt: String,
        restoring history: [ChatMessage],
        onModelReady: @MainActor () -> Void,
        onChunk: @MainActor (String) -> Void
    ) async throws {
        if session == nil {
            let configuration = ModelConfiguration(id: Self.modelID)
            let loaded = try await #huggingFaceLoadModelContainer(configuration: configuration)
            try Task.checkCancellation()
            modelContainer = loaded

            let transcript = history.map { message -> Chat.Message in
                let role: Chat.Message.Role = message.role == .user ? .user : .assistant
                return Chat.Message(role: role, content: message.content)
            }
            session = ChatSession(
                loaded,
                instructions: SadanCore.modelInstructions,
                history: transcript
            )
            try Task.checkCancellation()
            onModelReady()
        }

        guard let session else {
            throw LocalModelError.sessionUnavailable
        }

        for try await chunk in session.streamResponse(to: prompt) {
            try Task.checkCancellation()
            onChunk(chunk)
        }
        try Task.checkCancellation()
    }
}

enum LocalModelError: LocalizedError {
    case sessionUnavailable

    var errorDescription: String? {
        "本地模型会话尚未建立，请重试。"
    }
}
