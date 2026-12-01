# Sadan iOS

Native SwiftUI app for iPhone. The deployment target is iOS 17, including the user's iOS 18.7.2 device.

## Current native milestone

- Native SwiftUI conversation interface with the approved minimal dark-purple direction.
- Local JSON persistence for messages and user-authored memories, plus JSON backup import/export.
- On-device inference through Apple's Metal GPU using MLX Swift.
- First model candidate: `iktino/Qwen3.5-4B-MLX-4bit-text` (Qwen3.5 4B, 4-bit MLX, text-only).
- Token-by-token streaming into the chat view.
- No API key, OpenRouter proxy, or remote inference endpoint.

The first model download requires an internet connection and approximately 2.4 GB of model files. Once downloaded, inference runs locally and can work offline. Model weights are downloaded from Hugging Face; this does not mean conversation content is sent there.

This is an integration milestone, not yet a verified release. The model has not been benchmarked on the user's iPhone 15 Pro. Actual memory use, thermal behavior, first-token latency, sustained tokens/second, and long-context quality must be tested on-device before calling it production-ready. The app currently keeps its live MLX chat session in memory; persistent transcript restoration into the model's KV cache is a follow-up task.

## Build an unsigned IPA

GitHub Actions runs on a macOS 26 runner with XcodeGen. Changes under `ios/` on `feature/native-ios-app` trigger **Build Sadan iOS IPA**. The workflow generates the Xcode project, resolves Swift packages, builds for iPhone without signing, and uploads the `Sadan-unsigned-IPA` artifact.

Download the artifact from the completed GitHub Actions run, then import it into a compatible signing tool and sign it with your own certificate and provisioning profile. Never upload a P12 file, certificate password, or provisioning profile to this repository.

For local builds, install Xcode 26 and XcodeGen, then run:

```bash
cd ios
xcodegen generate
cd ..
xcodebuild -project ios/Sadan.xcodeproj -scheme Sadan -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
```
