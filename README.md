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
- `.github/workflows/ios-compile-check.yml` — unsigned iOS device build and IPA artifact workflow.

## Build policy

The iOS compile workflow runs automatically when changes are pushed to `feature/native-ios-app`; it can also be started manually. It builds an unsigned iOS device app and uploads an unsigned IPA artifact. Do not treat an unsigned IPA as installable until it is signed with a valid provisioning profile. Static source review does not establish that the app compiles or runs successfully.

Generate the Xcode project with XcodeGen from the `ios` directory, then open the generated project in Xcode. Resolve only the committed package versions. The workflow packages the compiled app as an unsigned IPA for later signing and installation.

## Data

Conversation history and memories are stored locally in the app's Application Support directory. JSON backup export/import is available from the chat screen. The app excludes its conversation archive from device backups and applies iOS file protection.

## Current validation status

The latest app-source changes still require a fresh CI build and a final device acceptance test. Do not treat the selected model, memory behavior, or performance as validated until tested on the target iPhone.
