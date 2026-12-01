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

    func streamReply(
        to prompt: String,
        onModelReady: @MainActor () -> Void,
        onChunk: @MainActor (String) -> Void
    ) async throws {
        if session == nil {
            let configuration = ModelConfiguration(id: Self.modelID)
            let loaded = try await #huggingFaceLoadModelContainer(configuration: configuration)
            modelContainer = loaded
            session = ChatSession(
                loaded,
                instructions: SadanPersonality.systemPrompt
            )
            onModelReady()
        }

        guard let session else {
            throw LocalModelError.sessionUnavailable
        }

        for try await chunk in session.streamResponse(to: prompt) {
            onChunk(chunk)
        }
    }
}

enum LocalModelError: LocalizedError {
    case sessionUnavailable

    var errorDescription: String? {
        "本地模型会话尚未建立，请重试。"
    }
}
