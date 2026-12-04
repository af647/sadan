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

## Integrated full-version delivery strategy

The product direction is to build the companion and autonomous capabilities as one integrated Sadan release, rather than shipping a sequence of narrow feature releases. The phases below are engineering workstreams and dependency groupings, not separate user-facing release gates. Workstreams may proceed in parallel when their interfaces are agreed. Shared contracts (runtime state, cancellation, model resource arbitration, persistence, permissions and diagnostics) must be established early so parallel work remains compatible.

The team should not defer all testing until the end. Add unit and integration tests while implementing each module, use mocks for components still under development, and run integrated regression suites continuously. The final optimization pass happens after the feature-complete integrated build exists: profile memory and latency on iPhone 15 Pro, optimize model switching and cold starts, tune UI and animation, and remove redundant work without weakening correctness or offline behavior.

### Workstream A — Stabilize current app and model lifecycle

- Verify image message appears immediately, survives relaunch, and has a pending response.
- Verify successful, failed, cancelled, and interrupted image analysis each resolves the pending row correctly.
- Verify model download bytes, verification, loading, cache hit, failed download, resume and retry states.
- Verify safe-area layout on iPhone 15 Pro across keyboard visible/hidden, long messages, large text and image attachments.
- Verify cancellation releases model resources and prevents late messages.
- Verify text and vision model switching does not exceed practical device memory.

**Acceptance evidence:** Release build produces a real IPA artifact; install and device tests pass for the scenarios above. CI success alone is not proof of runtime correctness.

### Workstream B — Modular runtime

Introduce protocols and a composition root incrementally: `ModelServing`, `MemoryStore`, `PerceptionService`, `ToolExecuting`, and `TaskScheduling`. Move one responsibility at a time out of the conversation store. Add unit tests for orchestration, cancellation, error mapping and state transitions.

**Acceptance evidence:** UI can use a mock runtime in tests; model, memory and tool implementations can be replaced independently.

### Workstream C — Persona and long-term memory

Add versioned persona profile and ephemeral affect state. Add SQLite migrations and typed memory records, provenance, deduplication, retrieval ranking, explicit user edits/deletes and export. Keep emotional state separate from long-term factual memory.

**Acceptance evidence:** memory survives relaunch, retrieves relevant facts with provenance, supports correction/deletion, and never invents a remembered fact in tests.

### Workstream D — Authorized task execution

Add typed tools, a bounded planner, execution budget, cancellation, result verification and task history. Start with explicit, read-only local memory search, conversation search, and a combined memory-plus-conversation search, then local file search. Draft document creation may follow behind a separate write permission and clear user confirmation. Ask for confirmation before any destructive or externally visible action.

**Current implementation boundary:** the first orchestrator deterministically plans exactly one explicit read-only search step, including a combined scope that searches both memories and conversation in one operation. It requires the scoped `readLocalArchive` permission, limits interactive execution to one step / five results / 120 query characters, and verifies tool output before it can enter chat history. Conversation searches exclude the active search command so it cannot match itself. Search counts every match while retaining only the newest requested result window; equal timestamps use deterministic archive order. The executor runs on a dedicated actor rather than the UI actor, accepts immutable Sendable archive snapshots, and checks task cancellation during long scans. A dedicated main-actor `LocalTaskCoordinator` now owns the `LocalTaskScheduler` and `LocalTaskOrchestrator` together: it accepts immutable archive snapshots, executes the permission-bounded plan, validates cancellation/current-task identity, and publishes only a completed summary. `ConversationStore` no longer owns or calls the scheduler/orchestrator directly; it supplies snapshots and handles presentation plus persistence. Archive persistence has also been separated behind a main-actor `ArchivePersistenceCoordinator`: it owns snapshot versioning, DTO conversion, writer submission and flushes, while `ConversationStore` supplies immutable message/memory values and retains UI-facing save notices. Legacy archive loading, validation, import/export policy and streaming cadence remain in the store for now. The scheduler enforces one active task, exposes idle/running/cancelling states, separates cancellation requests from completion waiting, and provides cancel-and-wait cleanup before a new conversation starts. The UI disables conflicting sends and image actions while a local task is active. It has no write, delete, network, or external-action capability. Multi-step planning is not claimed as implemented yet.

**Acceptance evidence:** multi-step tasks complete end-to-end, stop safely on cancellation, and cannot invoke tools outside declared permissions. The current single-step foundation is covered by permission, budget, planner, result-contract, bounded-result, and deterministic-order tests.

### Workstream E — Multimodal perception

Improve image pipeline, then add on-device speech recognition/synthesis and document extraction behind adapters. Share turn context and memory while keeping model resource arbitration centralized.

**Acceptance evidence:** text/image/audio/document inputs work in mixed turns; offline-capable paths are tested offline; resource limits are enforced.

### Deferred — 3D character and embodied interface

3D character models, rigging, gaze, and speech-driven animation are out of the current integrated release scope. Do not add 3D assets, animation dependencies, or spend model memory and development time on this work during the current delivery. Reconsider only after the companion, memory, autonomous execution, and multimodal capabilities are complete and stable, and only if the user asks to resume it.

## Integrated release and final optimization

Deliver one feature-complete integrated candidate containing the core companion experience (consistent persona, emotion expression, durable memory, text/image/voice/document interaction) and the autonomous experience (planning, scoped tools, multi-step execution, task history and diagnostics). Do not label a feature complete merely because its UI exists; its offline behavior, persistence, failure state, cancellation and permission boundaries must work. 3D character presentation is intentionally excluded from this candidate.

After integration, perform a dedicated optimization and hardening pass:

- Profile cold start, first-token latency, sustained generation, image inference and model-switch time on the target iPhone.
- Measure peak memory and thermal behavior; enforce a shared model budget and unload inactive models.
- Validate model download progress, cache hits, checksum verification, supported resume behavior and retry UX.
- Test long conversations, large attachments, repeated image sends, cancellation races, background/foreground transitions and low-storage conditions.
- Verify SQLite migrations, crash recovery, backup/export and deletion behavior.
- Refine safe-area layout, dynamic type, accessibility and lightweight 2D interaction transitions.
- Remove debug-only code and unused dependencies; verify offline core functionality and absence of paid API requirements.

## Test strategy

- Unit tests: state machines, cancellation races, memory provenance, database migration, tool permission checks, planner limits.
- Integration tests: model manager with a controllable local test server (including interrupted and range-resumed downloads), mock model adapters, database restart/recovery.
- UI tests: keyboard/safe area, dynamic type, long content, attachment pending/error states.
- Device tests: cold start, memory pressure, model switching, offline use, background/foreground transitions and repeated image sends on iPhone 15 Pro.
- Release evidence: CI run URL, IPA artifact ID/size, checksum, and explicit device-test status. Never claim a test was run unless its result is recorded.

## Immediate implementation priority

1. Finish cancellation and model-resource lifecycle, including safe text/vision model handoff and prevention of late replies.
2. Establish typed memory provenance and backward-compatible archive migration before introducing automatic memory suggestions.
3. Extract orchestration behind small protocols; establish the permission-aware local task registry with explicit read-only memory/conversation search first, then add bounded planning, cancellation and result verification.
4. Add offline-first speech and document adapters after model/resource arbitration is reliable.
5. Run integrated build, backup/import, cancellation and iPhone device regression tests continuously; reserve the dedicated latency, memory and UI optimization pass for the feature-complete candidate.

Do not begin a broad rewrite until these invariants are tested. 3D character work is deferred and is not part of this delivery.