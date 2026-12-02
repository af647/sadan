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

Generate the Xcode project from `project.yml` using XcodeGen. The canonical dependency lockfile is `Package.resolved`. Both `.github/workflows/build.yml` and `.github/workflows/build_ipa.yml` are manual-only. Do not dispatch either workflow without the user's explicit instruction.

## Device acceptance

Before release, verify on the target iPhone:

1. First model download and model load.
2. First-token and full-response latency in Chinese.
3. Conversation restoration after force quit and relaunch.
4. Memory retrieval and explicit deletion.
5. Sustained generation, thermal throttling, and peak memory.
6. Offline inference after the model has downloaded.
7. Backup export/import round-trip.


## Local image understanding (implementation in progress)

- The text-only chat model remains unchanged.
- Image selection now writes a temporary JPEG into the app's temporary directory and displays a preview in the composer.
- Sending an image calls the separate MLX Swift VLM engine, then passes its Chinese analysis into the existing text conversation. The selected image file is deleted after successful analysis.
- The VLM candidate was reduced from Qwen2.5-VL 3B 4-bit to `mlx-community/Qwen2-VL-2B-Instruct-4bit` to reduce model memory and download requirements.
- Before vision inference, the text model's session and container references are released. Before the next text message, the vision container is released. This is an explicit model handoff; actual memory reclamation still needs device measurement.
- The image pipeline rejects missing files and compressed images larger than 15 MB, caps the prompt at 2,000 characters, checks cancellation during generation, and reports empty model responses explicitly. The photo picker also rejects source data larger than 40 MB.
- The composer bounds document imports to 12 MB and 200 PDF pages, limits extracted text to 12,000 characters, and guards overlapping photo selections. It can cancel image analysis; on cancellation the selected image and draft remain available for retry. A successful analysis is forwarded into the normal text chat and then the temporary image is deleted.
- Text-model download cancellation is wired to the pinned Hugging Face downloader. Vision-model download cancellation is cooperative; cancellation during MLX weight loading may wait until the current load step returns. This is not build-verified. Confirm MLX Swift API compatibility, cancellation responsiveness, temporary-file cleanup on failure or app termination, memory pressure, and image-question quality on iPhone 15 Pro before treating it as release-ready.
- No build or deployment has been started.
