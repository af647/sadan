# Sadan

Sadan is a native iPhone chat app designed around a locally running language model.

## Current app

- Native SwiftUI interface for iOS 17 and later.
- On-device inference through MLX and the Qwen3.5 4B 4-bit text model.
- Local conversation history and explicit long-term memories.
- Local memory retrieval without a second model call.
- JSON conversation and memory backup/import.
- No hosted inference API, API key, backend server, browser client, or 3D character.

## Model

The current model candidate is `iktino/Qwen3.5-4B-MLX-4bit-text`. The first launch requires an internet connection to download approximately 2.4 GB of model files. Inference is intended to run on-device after download.

The model has not yet been validated on the target iPhone. Real-device testing is still required for model loading, generation latency, memory pressure, thermal behavior, and offline operation.

## Project layout

- `ios/Sadan/` — SwiftUI app, local model engine, conversation storage, and memory retrieval.
- `ios/project.yml` — XcodeGen project definition.
- `ios/Package.resolved` — pinned Swift package dependencies.
- `.github/workflows/build.yml` — manual-only Debug unsigned iOS build fallback.
- `.github/workflows/build_ipa.yml` — Release unsigned IPA build for pushes to `main` and `feature/native-ios-app`, pull requests, and manual dispatch.

## Build policy

The primary `build_ipa.yml` workflow runs on pushes to `main` and `feature/native-ios-app`, on pull requests (including stacked pull requests), and on manual dispatch. The separate `build.yml` workflow is a manual-only Debug fallback.

Both workflows compile an unsigned iOS device app and upload an unsigned IPA artifact. An unsigned IPA is not installable until it is signed with a valid provisioning profile. A successful CI build proves compilation and packaging only; it does not establish that the app runs correctly on a physical iPhone.

Generate the Xcode project with XcodeGen from the `ios` directory, then open the generated project in Xcode. Resolve only the committed package versions. The workflows package the compiled app as an unsigned IPA for later signing and installation.

## Data

Conversation history and memories are stored locally in the app's Application Support directory. JSON backup export/import is available from the chat screen. The app excludes its conversation archive from device backups and applies iOS file protection.

## Current validation status

The latest Release CI build validates the current `main` source and produces an unsigned IPA. The selected model, memory behavior, performance, offline operation, and user experience still require acceptance testing on the target iPhone 15 Pro. Static source review and CI compilation do not replace device validation.
