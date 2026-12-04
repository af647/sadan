import Foundation

/// Coordinates explicit, foreground-only local tasks independently of chat storage.
/// It owns planning, execution, cancellation and result validation; the conversation
/// store only supplies immutable snapshots and decides how to present a completed result.
@MainActor
final class LocalTaskCoordinator {
    private let scheduler = LocalTaskScheduler()
    private let orchestrator: LocalTaskOrchestrator

    init(orchestrator: LocalTaskOrchestrator = LocalTaskOrchestrator()) {
        self.orchestrator = orchestrator
    }

    var isRunning: Bool {
        scheduler.isRunning
    }

    @discardableResult
    func start(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory],
        onStateChange: @escaping @MainActor @Sendable (Bool) -> Void,
        onResult: @escaping @MainActor @Sendable (String) -> Void
    ) -> UUID? {
        let orchestrator = self.orchestrator
        let taskID = scheduler.start { [weak self] taskID in
            defer { onStateChange(false) }

            let summary: String
            do {
                summary = try await orchestrator.execute(
                    request,
                    messages: messages,
                    memories: memories,
                    grantedPermissions: [.readLocalArchive]
                ).formattedSummary
            } catch is CancellationError {
                return
            } catch {
                summary = "本地任务没有执行：\\(error.localizedDescription)"
            }

            guard let self,
                  self.scheduler.isCurrent(taskID),
                  !Task.isCancelled else { return }

            onResult(summary)
        }

        if taskID != nil {
            onStateChange(true)
        }
        return taskID
    }

    func cancelAndWait() async {
        await scheduler.cancelAndWait()
    }
}
