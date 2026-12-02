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
