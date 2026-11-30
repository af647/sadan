# Sadan iOS

This directory contains the first native SwiftUI app target. The deployment target is iOS 17, so it includes iOS 18.7.2 devices.

## Current scope

- Native SwiftUI chat shell.
- On-device JSON persistence for messages and user-authored memories.
- JSON backup export/import.
- Sadan personality core ported into the native app.

The current milestone is a native app shell. It does **not yet run a language model**: the composer currently saves messages locally without generating assistant replies. Local model runtime integration is a separate milestone. Do not describe this build as a functioning offline AI assistant.

## Build an unsigned IPA

GitHub Actions runs on a macOS runner with XcodeGen. Open Actions, choose **Build Sadan iOS IPA**, and run the workflow. It also runs after changes to `ios/` on the `feature/native-ios-app` branch. Download the `Sadan-unsigned-IPA` artifact, import it into a compatible signing tool, and sign it with your own certificate and provisioning profile. Never upload a P12 file, certificate password, or provisioning profile to this repository.

For local builds, install Xcode and XcodeGen, then run `cd ios && xcodegen generate` followed by `xcodebuild -project ios/Sadan.xcodeproj -scheme Sadan -sdk iphoneos CODE_SIGNING_ALLOWED=NO build`.
