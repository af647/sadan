import Foundation
import MLX
import MLXLMCommon
import MLXHuggingFace
import MLXVLM
import HuggingFace
import Tokenizers

/// Separate on-device vision model. The existing text model remains untouched.
@MainActor
final class LocalVisionEngine {
    static let modelID = "mlx-community/Qwen2-VL-2B-Instruct-4bit"

    private var modelContainer: ModelContainer?
    private var modelLoadTask: Task<ModelContainer, Error>?
    private var hasAllocatedModelResources = false
    private(set) var isLoading = false
    private var activeLoadID: UUID?
    var onStatusChange: ((String) -> Void)?
    var onProgressChange: ((Double, String) -> Void)?

    /// Drops the model container so its weights can be reclaimed before loading the text model.
    func unload() {
        // Invalidate progress callbacks before cancelling: cancellation handlers may
        // schedule MainActor work that runs after this method returns.
        activeLoadID = nil
        modelLoadTask?.cancel()
        modelLoadTask = nil

        // Drop the cached container even when no load is currently active.
        modelContainer = nil
        hasAllocatedModelResources = false
        // An in-flight MLX load may finish a non-interruptible step after cancel().
        // Clear again in its stale-result path below, after that task has returned.
        Memory.clearCache()
    }

    func analyze(imageURL: URL, prompt: String = "请详细描述这张图片，并回答用户的问题。") async throws -> String {
        // Main-actor methods are reentrant across await points. Hold this guard for
        // the entire load + inference operation, not just the initial model download.
        guard !isLoading else { throw LocalVisionError.conversationBusy }
        try Task.checkCancellation()
        guard imageURL.isFileURL,
              FileManager.default.fileExists(atPath: imageURL.path) else {
            throw LocalVisionError.invalidImage
        }
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: imageURL.path)
        let fileSize = (fileAttributes[.size] as? NSNumber)?.intValue ?? 0
        guard fileSize > 0, fileSize <= 15 * 1024 * 1024 else {
            throw LocalVisionError.imageTooLarge
        }
        let safePrompt = String(prompt.prefix(2_000))
        isLoading = true
        defer {
            isLoading = false
            activeLoadID = nil
        }
        let container: ModelContainer
        if let modelContainer {
            container = modelContainer
        } else {
            onStatusChange?("正在下载并加载本地视觉模型，首次使用需要下载模型文件……")
            let loadID = UUID()
            activeLoadID = loadID
            // Even a failed or cancelled load may have populated MLX buffers.
            // Keep the cleanup obligation until unload() runs on every exit path.
            hasAllocatedModelResources = true
            let configuration = ModelConfiguration(id: Self.modelID)
            let loadProgress = LoadProgressHandlers(
                download: { [weak self] progress in
                    let fraction = min(max(progress.fractionCompleted, 0), 1)
                    Task { @MainActor [weak self] in
                        guard let self, self.activeLoadID == loadID else { return }
                        self.onProgressChange?(fraction, "正在下载视觉模型……")
                    }
                },
                weights: { [weak self] progress in
                    let fraction = min(max(progress.fractionCompleted, 0), 1)
                    Task { @MainActor [weak self] in
                        guard let self, self.activeLoadID == loadID else { return }
                        self.onProgressChange?(fraction, "正在从本机读取视觉模型……")
                    }
                }
            )
            // Keep an explicit handle to the unstructured load task. Cancelling the
            // SwiftUI image-analysis task alone does not automatically cancel a Task
            // created here, so forward cancellation to the actual downloader/load task.
            let loadTask = Task<ModelContainer, Error> {
                try await VLMModelFactory.shared.loadContainer(
                    from: #hubDownloader(),
                    using: #huggingFaceTokenizerLoader(),
                    configuration: configuration,
                    progress: loadProgress
                )
            }
            modelLoadTask = loadTask

            let loaded: ModelContainer
            do {
                loaded = try await withTaskCancellationHandler {
                    try await loadTask.value
                } onCancel: { [weak self] in
                    loadTask.cancel()
                    Task { @MainActor [weak self] in
                        guard let self, self.activeLoadID == loadID else { return }
                        self.activeLoadID = nil
                        self.onStatusChange?("已请求停止，正在结束模型下载或载入……")
                    }
                }

                // unload() can invalidate this load while MLX is finishing a
                // non-interruptible step. Do not install a result from an old load.
                try Task.checkCancellation()
                guard activeLoadID == loadID else { throw CancellationError() }
                modelLoadTask = nil
                modelContainer = loaded
                container = loaded
            } catch {
                // Only mutate the active load's bookkeeping. A stale completion
                // must not clear a newer task or overwrite its state.
                if activeLoadID == loadID {
                    modelLoadTask = nil
                    activeLoadID = nil
                    hasAllocatedModelResources = false
                }
                // If unload() invalidated this task, its earlier cache clear may
                // have happened before MLX finished allocating late buffers.
                Memory.clearCache()
                throw error
            }
        }

        onProgressChange?(1, "视觉模型已就绪")
        onStatusChange?("正在读取图片并准备视觉输入……")
        try Task.checkCancellation()
        let stream = try await container.perform { context in
            // Keep the image token budget bounded for phone-class memory and latency.
            // 672px preserves useful detail while avoiding the much larger 1024px
            // vision sequence used by the previous implementation.
            let input = UserInput(
                prompt: .text(safePrompt),
                images: [.url(imageURL)],
                processing: .init(
                    resize: CGSize(width: 672, height: 672),
                    maxPixels: 672 * 672
                )
            )
            let prepared = try await context.processor.prepare(input: input)
            return try MLXLMCommon.generate(
                input: prepared,
                parameters: GenerateParameters(maxTokens: 384, temperature: 0.2),
                context: context
            )
        }
        onStatusChange?("正在理解图片内容……")

        var response = ""
        for await generation in stream {
            try Task.checkCancellation()
            if case .chunk(let chunk) = generation {
                response += chunk
            }
        }
        let result = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw LocalVisionError.emptyResponse }
        return result
    }
}

enum LocalVisionError: LocalizedError {
    case invalidImage
    case emptyResponse
    case imageTooLarge
    case conversationBusy

    var errorDescription: String? {
        switch self {
        case .conversationBusy:
            return "当前正在生成文字回复，请等回复结束后再分析图片。"
        case .invalidImage:
            return "找不到图片文件，可能已被移除。请重新选择图片。"
        case .emptyResponse:
            return "视觉模型没有返回内容，请重试。"
        case .imageTooLarge:
            return "图片文件过大。请重新选择图片，应用会自动压缩后再分析。"
        }
    }
}
