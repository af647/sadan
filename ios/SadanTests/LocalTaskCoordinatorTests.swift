import XCTest
@testable import Sadan

@MainActor
final class LocalTaskCoordinatorTests: XCTestCase {
    func testCoordinatorRunsSearchAndReturnsOnlyValidatedSummary() async {
        let coordinator = LocalTaskCoordinator()
        let memory = SadanMemory(content: "用户确认喜欢黑紫色主题", source: .userConfirmed)
        var stateChanges: [Bool] = []
        var result: String?

        let taskID = coordinator.start(
            LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5),
            messages: [],
            memories: [memory],
            onStateChange: { stateChanges.append($0) },
            onResult: { result = $0 }
        )

        XCTAssertNotNil(taskID)
        XCTAssertEqual(stateChanges, [true])
        XCTAssertTrue(coordinator.isRunning)

        while coordinator.isRunning {
            await Task.yield()
        }

        XCTAssertEqual(stateChanges, [true, false])
        XCTAssertTrue(result?.contains("找到 1 条") == true)
        XCTAssertTrue(result?.contains(memory.content) == true)
    }

    func testCoordinatorCancellationDoesNotPublishLateResult() async {
        let coordinator = LocalTaskCoordinator(
            orchestrator: LocalTaskOrchestrator(executor: DelayedLocalTaskExecutor())
        )
        var stateChanges: [Bool] = []
        var result: String?

        let taskID = coordinator.start(
            LocalTaskRequest(scope: .conversation, query: "等待", maximumResults: 5),
            messages: [],
            memories: [],
            onStateChange: { stateChanges.append($0) },
            onResult: { result = $0 }
        )

        XCTAssertNotNil(taskID)
        XCTAssertTrue(coordinator.isRunning)
        await Task.yield()
        await coordinator.cancelAndWait()

        XCTAssertFalse(coordinator.isRunning)
        XCTAssertEqual(stateChanges, [true, false])
        XCTAssertNil(result)
    }
}

private actor DelayedLocalTaskExecutor: ToolExecuting {
    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) async throws -> LocalTaskResult {
        try await Task.sleep(for: .seconds(60))
        return LocalTaskResult(scope: request.scope, query: request.query, matches: [], totalMatches: 0)
    }
}
