import Foundation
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
    private(set) var isLoading = false

    /// Drops the model container so its weights can be reclaimed before loading the text model.
    func unload() {
        modelContainer = nil
    }

    func analyze(imageURL: URL, prompt: String = "请详细描述这张图片，并回答用户的问题。") async throws -> String {
        let container: ModelContainer
        if let modelContainer {
            container = modelContainer
        } else {
            isLoading = true
            defer { isLoading = false }
            let configuration = ModelConfiguration(id: Self.modelID)
            let loaded = try await VLMModelFactory.shared.loadContainer(
                from: #hubDownloader(),
                using: #huggingFaceTokenizerLoader(),
                configuration: configuration
            )
            modelContainer = loaded
            container = loaded
        }

        let input = UserInput(
            prompt: prompt,
            images: [.url(imageURL)],
            processing: .init(resize: .init(width: 1024, height: 1024))
        )

        let stream = try await container.perform { context in
            let prepared = try await context.processor.prepare(input: input)
            return try MLXLMCommon.generate(
                input: prepared,
                parameters: GenerateParameters(temperature: 0.2, maxTokens: 768),
                context: context
            )
        }

        var response = ""
        for await generation in stream {
            if case .chunk(let chunk) = generation {
                response += chunk
            }
        }
        return response.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
