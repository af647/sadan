import Foundation

enum LocalTaskSchedulerState: Equatable, Sendable {
    case idle
    case running(UUID)
    case cancelling(UUID)
}

/// Owns the lifecycle of one foreground local task.
/// All state transitions are main-actor isolated; task work may await background actors.
@MainActor
final class LocalTaskScheduler {
    private(set) var state: LocalTaskSchedulerState = .idle
    private var task: Task<Void, Never>?

    var isRunning: Bool {
        state != .idle
    }

    @discardableResult
    func start(
        operation: @escaping @MainActor @Sendable (UUID) async -> Void
    ) -> UUID? {
        guard state == .idle else { return nil }
        let id = UUID()
        state = .running(id)
        task = Task { [weak self] in
            await operation(id)
            self?.finish(id)
        }
        return id
    }

    func isCurrent(_ id: UUID) -> Bool {
        switch state {
        case .running(let activeID), .cancelling(let activeID):
            return activeID == id
        case .idle:
            return false
        }
    }

    func cancelAndWait() async {
        guard let task else { return }
        let id: UUID
        switch state {
        case .running(let activeID), .cancelling(let activeID):
            id = activeID
        case .idle:
            return
        }
        state = .cancelling(id)
        task.cancel()
        await task.value
        finish(id)
    }

    private func finish(_ id: UUID) {
        guard isCurrent(id) else { return }
        task = nil
        state = .idle
    }
}
