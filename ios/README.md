# Sadan iOS

Native SwiftUI chat app for iPhone. Deployment target: iOS 17.

## Runtime

- `SadanApp.swift` — app entry point and lifecycle persistence.
- `ChatView.swift` — minimal dark/purple chat interface, memory controls, and JSON backup UI.
- `ConversationStore.swift` — local messages, generation lifecycle, memory commands, persistence, and backup validation.
- `LocalModelEngine.swift` — MLX model loading and streaming generation.
- `MemoryRetriever.swift` — deterministic on-device memory relevance ranking.
- `SadanCore.swift` and `Personality.swift` — model instructions and conversational style.

## Model

Current candidate: `iktino/Qwen3.5-4B-MLX-4bit-text`, approximately 2.4 GB. The first download requires internet access. Inference is intended to run locally afterward; no hosted inference endpoint or API key is configured.

This model has not yet been benchmarked on the target iPhone. Model loading, first-token latency, response time, memory pressure, thermal behavior, long-context quality, and airplane-mode inference still require real-device validation.

## Data

Messages and memories are stored in `sadan-conversation.json` in the app's Application Support directory. The app supports explicit memory commands and manual JSON backup/import. Imported archives are size- and record-validated before replacing local data.

## Project configuration

Generate the Xcode project from `project.yml` using XcodeGen. The canonical dependency lockfile is `Package.resolved`. The unsigned iOS compile workflow is manual-only and must not be triggered without the user's explicit instruction. No IPA packaging workflow is maintained.

## Device acceptance

Before release, verify on the target iPhone:

1. First model download and model load.
2. First-token and full-response latency in Chinese.
3. Conversation restoration after force quit and relaunch.
4. Memory retrieval and explicit deletion.
5. Sustained generation, thermal throttling, and peak memory.
6. Offline inference after the model has downloaded.
7. Backup export/import round-trip.


## Local image understanding (in progress)

- The text-only chat model remains unchanged.
- A separate MLX Swift VLM engine is being added with `MLXVLM`.
- Candidate model: `mlx-community/Qwen2.5-VL-3B-Instruct-4bit` (about 3.07 GB of model weights on Hugging Face).
- The VLM is loaded on demand and kept separate from the text model to avoid increasing normal text-chat startup cost.
- Image OCR via Apple Vision remains a lightweight fallback for extracting visible text.
- The VLM path is not yet wired into `ConversationStore.send()` or the attachment UI. It must not be presented as user-ready until image persistence, attachment-to-message plumbing, cancellation, memory pressure handling, and on-device iPhone 15 Pro tests are complete.
- Do not load the text and vision models simultaneously by default; unload/release one before loading the other unless device testing proves the memory budget safe.
