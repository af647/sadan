import Foundation

/// Temporary diagnostic engine.
/// This branch intentionally removes MLX packages to isolate the Xcode
/// project/dependency-graph failure. It is not the production local model.
@MainActor
final class LocalModelEngine {
    static let modelID = "diagnostic-build-only"

    func streamReply(
        to prompt: String,
        restoring history: [ChatMessage],
        onModelReady: @MainActor () -> Void,
        onChunk: @MainActor (String) -> Void
    ) async throws {
        onModelReady()
        throw LocalModelError.modelTemporarilyDisabled
    }
}

enum LocalModelError: LocalizedError {
    case modelTemporarilyDisabled

    var errorDescription: String? {
        "这是构建诊断版本：本地模型暂时停用，聊天界面和本地记忆用于验证 iOS 工程能否成功编译。"
    }
}
