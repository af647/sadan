# Sadan iOS

Native SwiftUI app for iPhone. Deployment target: iOS 17 (compatible target for the user's iOS 18.7.2 device; device verification remains required).

## Runtime architecture

- `SadanCore`: core runtime identity and decision priorities, separated from conversational style.
- `SadanPersonality`: natural Chinese voice and relationship style.
- `LocalModelEngine`: MLX-backed local model session; no hosted inference endpoint is configured.
- `ConversationStore`: local transcript persistence, streaming UI updates, explicit memory commands, backup import/export.
- `MemoryRetriever`: deterministic local relevance ranking. It selects a small set of memories per turn without a second model call.

## Model

Current candidate: `iktino/Qwen3.5-4B-MLX-4bit-text` (Qwen3.5 4B, 4-bit MLX, text-only). The first download requires internet access and approximately 2.4 GB. Once downloaded, inference is intended to run offline. Model weights are fetched from Hugging Face; conversation prompts are passed to the on-device model runtime, not a hosted inference API.

This model is a candidate, not yet a validated winner. The app has not been benchmarked on the target iPhone 15 Pro. First-token latency, complete response time, memory pressure, thermal behavior, and long-context quality must be measured on-device.

## Local data and memory

Conversation and memory data are stored in the app's Application Support directory as `sadan-conversation.json`.

- `记住：...` and `请记住：...` save explicit memories locally.
- `忘记：...` removes matching local memories.
- Individual memories can also be deleted from the memory sheet.
- JSON archive export/import supports manual backup and restore.

## Build

The Xcode project is generated from `project.yml` using XcodeGen. GitHub Actions currently runs an unsigned iOS Simulator compile check only. It does not create an IPA; device packaging will be a separate final step after compilation and model validation.

## Device acceptance tests

The app is not release-ready until tested on the target iPhone (iPhone 15 Pro, iOS 18.7.2):

1. Cold model download, model load, and first-token latency.
2. Warm first-token latency and complete response time for Chinese prompts.
3. Long conversation restoration after force quit and relaunch.
4. Memory retrieval relevance and explicit memory deletion.
5. Sustained generation, thermal throttling, and peak memory.
6. Airplane-mode inference after the first model download.
7. Export/import round-trip and app reinstall behavior.

Do not treat simulator timings or third-party benchmark numbers as device validation.

## Interactive 3D companion

- `SadanStageView` hosts the real-time SceneKit stage in the SwiftUI home screen.
- Drag to rotate the camera, pinch to zoom, and tap the character for a touch reaction.
- Eye gaze follows the active touch point; idle blinking and gentle breathing are procedural.
- The latest assistant reply is mapped locally to a small expression state (happy, shy, curious, sleepy, sad, neutral). This is a lightweight keyword bridge, not a claim of semantic facial animation.

### Production character asset

The stage first looks for `Sadan.usdz` in the app bundle. If it is absent, it displays a temporary procedural placeholder. The production model should provide named nodes:

- `sadan-face`
- `sadan-mouth`
- `sadan-eye-left` and `sadan-eye-right`
- optional `sadan-hair-tail-left` and `sadan-hair-tail-right`

The previous V11 GLB was audited and rejected as a production base: it has segmented low-detail geometry, no skinning, no facial morph targets, and no texture maps. The V12 brief requires a genuine high-fidelity rebuild with a deforming humanoid rig, facial blendshapes, PBR textures, and editable source. Do not relabel a cosmetic revision as V12. A Blender-capable modeling environment is required for that work.
