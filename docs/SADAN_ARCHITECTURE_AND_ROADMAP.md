# Sadan Architecture and Delivery Plan

## Product direction

Sadan is a private iOS AI that combines a consistent companion persona with useful, user-authorized task execution. Local-first, offline-capable operation and zero mandatory recurring cost are architectural requirements, not optional enhancements.

Primary validation device: iPhone 15 Pro. The app must remain useful without network access after model assets have been downloaded. Network-dependent capabilities such as web search are optional adapters and must never be required for core chat, memory, or local tools.

## Current baseline

The repository already contains a SwiftUI iOS application, MLX-based local text and vision model paths, local conversation persistence, and a first memory retrieval implementation. The image-message flow has been changed to persist the attachment and pending assistant row before inference. These changes still require device validation. Do not treat source presence or CI compilation as proof of correct runtime behavior.

## Target architecture

Keep modules behind small Swift protocols and inject implementations through a composition root. Avoid turning the current conversation store into a service locator or putting model, memory, and tool orchestration in a view.

- **App / Presentation**: SwiftUI views, view models, navigation, accessibility and safe-area layout. Views render observable state and dispatch user intents; they do not load models or write database records directly.
- **Runtime / Orchestration**: `SadanRuntime` coordinates user turns, context assembly, model selection, tool calls, cancellation and response streaming. It owns a per-turn task/cancellation token and explicit lifecycle states.
- **Persona**: stable persona profile plus a bounded, ephemeral affect state. Affect influences expression, not factual claims or tool permissions. Persona data is versioned and testable.
- **Memory**: SQLite-backed stores for conversation references and curated memories; typed records include source, created/updated timestamps, confidence, sensitivity, and user-control state. Retrieval returns evidence with provenance. Consolidation is asynchronous, deduplicates carefully, and never silently promotes model guesses into facts.
- **Models**: a model registry and manager for download, checksum/size validation, cache, load/unload, progress, cancellation, and recovery. Text and vision models share a memory budget and should not be resident concurrently by default on iPhone 15 Pro.
- **Perception**: adapters for image understanding, speech recognition/synthesis, and document extraction. Each adapter has bounded input, explicit status, cancellation and typed errors.
- **Agents / Tools**: typed tool registry, planner, executor and result verifier. Tools declare input schema, required permission, side effects, cancellation behavior and offline availability. Destructive or externally visible actions require explicit confirmation.
- **Storage**: SQLite for structured state; Application Support for model and attachment files; atomic writes, backup policy, schema migrations and export/import.
- **Diagnostics**: local health report for model assets, database integrity, storage capacity, memory pressure, last failures and task lifecycle. Diagnostics must not collect or upload private conversation content.

## Non-negotiable runtime contracts

1. Every long-running operation has an observable state machine: queued, preparing, running, cancelling, completed, failed or cancelled.
2. Cancellation is cooperative and checked before and after every awaited download, model load, preprocessing, inference, database write and tool execution boundary. A cancelled turn cannot append a late response.
3. Model downloads report byte-based progress when the transport exposes it, distinguish downloading from verifying and loading, support resume only when the server and downloader support valid range requests, and verify final size/checksum before marking ready. Cached models report a cache-hit state rather than a fake 1-to-100 progress animation.
4. Model load and inference report separate phases. Progress must reflect actual callbacks; never synthesize percentages for work that provides no measurable progress.
5. One model lease at a time under a memory budget. Vision work releases its model lease after inference; model switching unloads the prior model and handles memory warnings.
6. Image attachments are persisted before inference begins. Pending assistant messages always resolve to completed, cancelled, or a visible actionable error state.
7. Database writes are transactional. Migrations are versioned, tested against old fixtures, and recoverable from interrupted launches.
8. Tool execution is least-privilege. Read-only local tools may run within granted app sandbox access; writes, deletion, sharing, network access, and external side effects require explicit scoped permission and confirmation.
9. Memory retrieval is evidence-based. The model is told which statements are remembered facts versus uncertain inferences; users can inspect, correct, export and delete memories.
10. Core chat, stored memories and downloaded models remain usable offline. No paid API, account, subscription, or hidden fallback is permitted.

## Delivery phases and acceptance tests

### Phase 0 — Stabilize the current app

- Verify image message appears immediately, survives relaunch, and has a pending response.
- Verify successful, failed, cancelled, and interrupted image analysis each resolves the pending row correctly.
- Verify model download bytes, verification, loading, cache hit, failed download, resume and retry states.
- Verify safe-area layout on iPhone 15 Pro across keyboard visible/hidden, long messages, large text and image attachments.
- Verify cancellation releases model resources and prevents late messages.
- Verify text and vision model switching does not exceed practical device memory.

**Exit gate:** Release build produces a real IPA artifact; install and device tests pass for the scenarios above. CI success alone is not the exit gate.

### Phase 1 — Modular runtime

Introduce protocols and a composition root incrementally: `ModelServing`, `MemoryStore`, `PerceptionService`, `ToolExecuting`, and `TaskScheduling`. Move one responsibility at a time out of the conversation store. Add unit tests for orchestration, cancellation, error mapping and state transitions.

**Exit gate:** UI can use a mock runtime in tests; model, memory and tool implementations can be replaced independently.

### Phase 2 — Persona and long-term memory

Add versioned persona profile and ephemeral affect state. Add SQLite migrations and typed memory records, provenance, deduplication, retrieval ranking, explicit user edits/deletes and export. Keep emotional state separate from long-term factual memory.

**Exit gate:** memory survives relaunch, retrieves relevant facts with provenance, supports correction/deletion, and never invents a remembered fact in tests.

### Phase 3 — Authorized task execution

Add typed tools, a bounded planner, execution budget, cancellation, result verification and task history. Start with local read-only file search and document creation. Ask for confirmation before any destructive or externally visible action.

**Exit gate:** multi-step tasks complete end-to-end, stop safely on cancellation, and cannot invoke tools outside declared permissions.

### Phase 4 — Multimodal perception

Improve image pipeline, then add on-device speech recognition/synthesis and document extraction behind adapters. Share turn context and memory while keeping model resource arbitration centralized.

**Exit gate:** text/image/audio/document inputs work in mixed turns; offline-capable paths are tested offline; resource limits are enforced.

### Deferred — 3D character and embodied interface

3D character models, rigging, gaze, and speech-driven animation are explicitly out of the current release scope. Do not add 3D assets, animation dependencies, or spend model memory and development time on this work during the current delivery. Reconsider only after the companion, memory, autonomous execution, and multimodal capabilities are complete and stable, and only if the user asks to resume it.

## Test strategy

- Unit tests: state machines, cancellation races, memory provenance, database migration, tool permission checks, planner limits.
- Integration tests: model manager with a controllable local test server (including interrupted and range-resumed downloads), mock model adapters, database restart/recovery.
- UI tests: keyboard/safe area, dynamic type, long content, attachment pending/error states.
- Device tests: cold start, memory pressure, model switching, offline use, background/foreground transitions and repeated image sends on iPhone 15 Pro.
- Release evidence: CI run URL, IPA artifact ID/size, checksum, and explicit device-test status. Never claim a test was run unless its result is recorded.

## Immediate engineering milestones

1. Complete Phase 0 cancellation and resource lifecycle. Trace image analysis from the SwiftUI action through `ConversationStore` and `LocalVisionEngine`. Ensure cancellation reaches model acquisition and inference, and serialize text/vision model ownership so they cannot overlap unintentionally.
2. Establish memory provenance and migration compatibility before automatic memory extraction. User-confirmed memories must remain distinguishable from legacy records and future model-suggested candidates; model guesses must never silently become facts.
3. Extract orchestration behind small protocols, then add a permission-aware local task registry, bounded planner, cancellation, and result verification.
4. Add offline-first speech and document adapters after model/resource arbitration is reliable.

Do not begin a broad rewrite until these invariants are tested. 3D character work is deferred and is not part of this delivery.