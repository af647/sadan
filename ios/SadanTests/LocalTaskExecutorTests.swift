import XCTest
@testable import Sadan

final class LocalTaskExecutorTests: XCTestCase {
    func testMemorySearchPreservesProvenanceAndReturnsNewestFirst() async throws {
        let executor = LocalTaskExecutor()
        let older = SadanMemory(content: "喜欢黑紫色主题", createdAt: Date(timeIntervalSince1970: 1_700_000_000), source: .legacyUnverified)
        let newer = SadanMemory(content: "喜欢简约的黑紫色界面", createdAt: Date(timeIntervalSince1970: 1_710_000_000), source: .userConfirmed)
        let result = try await executor.execute(LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5), messages: [], memories: [older, newer])
        XCTAssertEqual(result.totalMatches, 2)
        XCTAssertEqual(result.matches.first?.content, newer.content)
        XCTAssertEqual(result.matches.first?.sourceLabel, "用户确认")
        XCTAssertEqual(result.matches.last?.sourceLabel, "来源未标注")
    }

    func testConversationSearchReturnsOnlyMatchingMessages() async throws {
        let matching = ChatMessage(role: .user, content: "继续完善本地任务执行")
        let unrelated = ChatMessage(role: .assistant, content: "今天天气不错")
        let result = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .conversation, query: "任务执行", maximumResults: 5), messages: [unrelated, matching], memories: [])
        XCTAssertEqual(result.totalMatches, 1)
        XCTAssertEqual(result.matches.first?.content, matching.content)
        XCTAssertEqual(result.matches.first?.sourceLabel, "用户")
    }

    func testCombinedSearchFindsBothMemoriesAndConversation() async throws {
        let memory = SadanMemory(content: "用户确认：喜欢黑紫色主题", source: .userConfirmed)
        let message = ChatMessage(role: .user, content: "之前聊过黑紫色界面")
        let result = try await LocalTaskExecutor().execute(
            LocalTaskRequest(scope: .all, query: "黑紫色", maximumResults: 5),
            messages: [message],
            memories: [memory]
        )

        XCTAssertEqual(result.scope, .all)
        XCTAssertEqual(result.totalMatches, 2)
        XCTAssertEqual(Set(result.matches.compactMap(\.sourceLabel)), Set(["用户确认", "用户"]))
        XCTAssertEqual(Set(result.matches.map(\.content)), Set([memory.content, message.content]))
    }

    func testResultLimitIsEnforced() async {
        do {
            _ = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .memories, query: "测试", maximumResults: 11), messages: [], memories: [])
            XCTFail("Expected invalid result limit")
        } catch { XCTAssertEqual(error as? LocalTaskError, .invalidResultLimit) }
    }

    func testEmptyAndOverlongQueriesAreRejected() async {
        do {
            _ = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .memories, query: "   ", maximumResults: 5), messages: [], memories: [])
            XCTFail("Expected empty query rejection")
        } catch { XCTAssertEqual(error as? LocalTaskError, .emptyQuery) }
        do {
            _ = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .conversation, query: String(repeating: "字", count: 121), maximumResults: 5), messages: [], memories: [])
            XCTFail("Expected long query rejection")
        } catch { XCTAssertEqual(error as? LocalTaskError, .queryTooLong) }
    }

    func testLegacyArchiveMemoryWithoutProvenanceRemainsUnverified() throws {
        let json = #"{ "id":"00000000-0000-0000-0000-000000000001", "content":"旧版记忆", "createdAt":0 }"#
        XCTAssertEqual(try JSONDecoder().decode(SadanMemory.self, from: Data(json.utf8)).source, .legacyUnverified)
    }

    func testLegacyPersistenceSnapshotWithoutProvenanceRemainsUnverified() throws {
        let json = #"{ "id":"00000000-0000-0000-0000-000000000002", "content":"旧版快照", "createdAt":"2026-12-04T10:00:00Z" }"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(MemoryDTO.self, from: Data(json.utf8)).source, .legacyUnverified)
    }

    func testOnlyExplicitLocalSearchCommandsAreParsed() {
        XCTAssertEqual(LocalTaskCommand.parse("本地搜索记忆：黑紫色")?.scope, .memories)
        XCTAssertEqual(LocalTaskCommand.parse("本地搜索记忆：黑紫色")?.query, "黑紫色")
        XCTAssertEqual(LocalTaskCommand.parse("搜索本地对话:任务执行")?.scope, .conversation)
        XCTAssertEqual(LocalTaskCommand.parse("本地搜索全部：黑紫色")?.scope, .all)
        XCTAssertNil(LocalTaskCommand.parse("帮我找找我们聊过的黑紫色"))
    }

    func testConversationHistorySnapshotExcludesCurrentSearchCommand() async throws {
        let earlierMessage = ChatMessage(role: .user, content: "之前聊过黑紫色界面")
        let currentCommand = ChatMessage(role: .user, content: "本地搜索对话：黑紫色")
        let history = LocalTaskCommand.historySnapshot(from: [earlierMessage, currentCommand])

        let result = try await LocalTaskExecutor().execute(
            LocalTaskRequest(scope: .conversation, query: "黑紫色", maximumResults: 5),
            messages: history,
            memories: []
        )

        XCTAssertEqual(history, [earlierMessage])
        XCTAssertEqual(result.totalMatches, 1)
        XCTAssertEqual(result.matches.first?.content, earlierMessage.content)
    }

    func testOrchestratorRequiresExplicitReadPermission() async {
        do {
            _ = try await LocalTaskOrchestrator().execute(LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5), messages: [], memories: [], grantedPermissions: [])
            XCTFail("Expected permission denial")
        } catch { XCTAssertEqual(error as? LocalTaskOrchestrationError, .permissionDenied) }
    }

    func testOrchestratorEnforcesExecutionBudgetBeforeCallingTool() async {
        let budget = LocalTaskExecutionBudget(maximumSteps: 1, maximumResults: 2, maximumQueryCharacters: 120)
        do {
            _ = try await LocalTaskOrchestrator().execute(LocalTaskRequest(scope: .conversation, query: "任务执行", maximumResults: 3), messages: [], memories: [], grantedPermissions: [.readLocalArchive], budget: budget)
            XCTFail("Expected budget rejection")
        } catch { XCTAssertEqual(error as? LocalTaskOrchestrationError, .resultBudgetExceeded) }
    }

    func testPlannerCreatesOnlyOneAllowlistedReadOnlyStep() {
        let plan = LocalTaskOrchestrator().plan(for: LocalTaskRequest(scope: .memories, query: "记忆", maximumResults: 5))
        XCTAssertEqual(plan.steps.count, 1)
        XCTAssertEqual(plan.steps.first?.tool, .searchMemories)
        XCTAssertEqual(plan.requiredPermissions, [.readLocalArchive])

        let combinedPlan = LocalTaskOrchestrator().plan(
            for: LocalTaskRequest(scope: .all, query: "黑紫色", maximumResults: 5)
        )
        XCTAssertEqual(combinedPlan.steps.count, 1)
        XCTAssertEqual(combinedPlan.steps.first?.tool, .searchAll)
    }

    func testOrchestratorExecutesExplicitLocalSearchWithinBudget() async throws {
        let memory = SadanMemory(content: "用户确认的黑紫色主题", source: .userConfirmed)
        let result = try await LocalTaskOrchestrator().execute(LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5), messages: [], memories: [memory], grantedPermissions: [.readLocalArchive])
        XCTAssertEqual(result.totalMatches, 1)
        XCTAssertEqual(result.matches.first?.content, memory.content)
    }

    func testOrchestratorRejectsInvalidToolOutput() async {
        do {
            _ = try await LocalTaskOrchestrator(executor: InvalidLocalTaskExecutor()).execute(LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5), messages: [], memories: [], grantedPermissions: [.readLocalArchive])
            XCTFail("Expected invalid tool result")
        } catch { XCTAssertEqual(error as? LocalTaskOrchestrationError, .invalidToolResult) }
    }

    func testSearchCountsAllMatchesButRetainsOnlyNewestRequestedResults() async throws {
        let memories = (0..<40).map { index in SadanMemory(content: "任务记录编号 \(index)", createdAt: Date(timeIntervalSince1970: TimeInterval(index))) }
        let result = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .memories, query: "任务记录", maximumResults: 2), messages: [], memories: memories)
        XCTAssertEqual(result.totalMatches, 40)
        XCTAssertEqual(result.matches.map(\.content), ["任务记录编号 39", "任务记录编号 38"])
    }

    func testEqualTimestampsUseStableNewestArchiveOrder() async throws {
        let timestamp = Date(timeIntervalSince1970: 1_710_000_000)
        let memories = ["第一条任务", "第二条任务", "第三条任务"].map { SadanMemory(content: $0, createdAt: timestamp) }
        let result = try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .memories, query: "任务", maximumResults: 3), messages: [], memories: memories)
        XCTAssertEqual(result.matches.map(\.content), ["第三条任务", "第二条任务", "第一条任务"])
    }

    func testPreCancelledSearchStopsBeforeScanningArchive() async {
        let memories = (0..<20_000).map { index in SadanMemory(content: "大量任务记录 \(index)") }
        let task = Task {
            try await LocalTaskExecutor().execute(LocalTaskRequest(scope: .memories, query: "任务", maximumResults: 5), messages: [], memories: memories)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // Expected.
        } catch { XCTFail("Unexpected error: \(error)") }
    }
}

private struct InvalidLocalTaskExecutor: ToolExecuting {
    func execute(_ request: LocalTaskRequest, messages: [ChatMessage], memories: [SadanMemory]) async throws -> LocalTaskResult {
        LocalTaskResult(scope: .conversation, query: "unexpected", matches: [], totalMatches: 0)
    }
}


@MainActor
final class LocalTaskSchedulerTests: XCTestCase {
    func testSchedulerRejectsOverlappingTasksAndReturnsToIdle() async {
        let scheduler = LocalTaskScheduler()
        let startedID = scheduler.start { _ in
            await Task.yield()
        }
        XCTAssertNotNil(startedID)
        XCTAssertTrue(scheduler.isRunning)
        XCTAssertNil(scheduler.start { _ in })
        while scheduler.isRunning {
            await Task.yield()
        }
        XCTAssertFalse(scheduler.isRunning)
        XCTAssertEqual(scheduler.state, .idle)
    }

    func testCancellationRequestExposesCancellingStateBeforeCleanup() async {
        let scheduler = LocalTaskScheduler()
        var observedCancellation = false
        let startedID = scheduler.start { _ in
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                observedCancellation = Task.isCancelled
            }
        }
        guard let startedID else {
            XCTFail("Expected task to start")
            return
        }
        XCTAssertEqual(scheduler.state, .running(startedID))

        scheduler.requestCancellation()
        scheduler.requestCancellation()

        XCTAssertEqual(scheduler.state, .cancelling(startedID))
        XCTAssertNil(scheduler.start { _ in })
        await scheduler.waitForCompletion()

        XCTAssertTrue(observedCancellation)
        XCTAssertFalse(scheduler.isRunning)
        XCTAssertEqual(scheduler.state, .idle)
    }

    func testCancellationOnIdleSchedulerIsANoOp() async {
        let scheduler = LocalTaskScheduler()
        scheduler.requestCancellation()
        await scheduler.waitForCompletion()
        XCTAssertEqual(scheduler.state, .idle)
        XCTAssertFalse(scheduler.isRunning)
    }

    func testCancelAndWaitConvenienceWaitsForCleanup() async {
        let scheduler = LocalTaskScheduler()
        var observedCancellation = false
        let startedID = scheduler.start { _ in
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                observedCancellation = Task.isCancelled
            }
        }
        XCTAssertNotNil(startedID)

        await scheduler.cancelAndWait()

        XCTAssertTrue(observedCancellation)
        XCTAssertEqual(scheduler.state, .idle)
    }
}
