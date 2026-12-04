import XCTest
@testable import Sadan

final class LocalTaskExecutorTests: XCTestCase {
    func testMemorySearchPreservesProvenanceAndReturnsNewestFirst() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            let older = SadanMemory(
                id: UUID(),
                content: "喜欢黑紫色主题",
                createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                source: .legacyUnverified
            )
            let newer = SadanMemory(
                id: UUID(),
                content: "喜欢简约的黑紫色界面",
                createdAt: Date(timeIntervalSince1970: 1_710_000_000),
                source: .userConfirmed
            )

            let result = try executor.execute(
                LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5),
                messages: [],
                memories: [older, newer]
            )

            XCTAssertEqual(result.totalMatches, 2)
            XCTAssertEqual(result.matches.count, 2)
            XCTAssertEqual(result.matches.first?.content, newer.content)
            XCTAssertEqual(result.matches.first?.sourceLabel, "用户确认")
            XCTAssertEqual(result.matches.last?.sourceLabel, "来源未标注")
        }
    }

    func testConversationSearchReturnsOnlyMatchingMessages() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            let matching = ChatMessage(
                role: .user,
                content: "我们之后继续完善本地任务执行",
                createdAt: Date(timeIntervalSince1970: 1_710_000_000)
            )
            let unrelated = ChatMessage(role: .assistant, content: "今天天气不错")

            let result = try executor.execute(
                LocalTaskRequest(scope: .conversation, query: "任务执行", maximumResults: 5),
                messages: [unrelated, matching],
                memories: []
            )

            XCTAssertEqual(result.totalMatches, 1)
            XCTAssertEqual(result.matches.first?.content, matching.content)
            XCTAssertEqual(result.matches.first?.sourceLabel, "用户")
        }
    }

    func testResultLimitIsEnforced() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            XCTAssertThrowsError(
                try executor.execute(
                    LocalTaskRequest(scope: .memories, query: "测试", maximumResults: 11),
                    messages: [],
                    memories: []
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskError, .invalidResultLimit)
            }
        }
    }

    func testEmptyAndOverlongQueriesAreRejected() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            XCTAssertThrowsError(
                try executor.execute(
                    LocalTaskRequest(scope: .memories, query: "   ", maximumResults: 5),
                    messages: [],
                    memories: []
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskError, .emptyQuery)
            }

            XCTAssertThrowsError(
                try executor.execute(
                    LocalTaskRequest(scope: .conversation, query: String(repeating: "字", count: 121), maximumResults: 5),
                    messages: [],
                    memories: []
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskError, .queryTooLong)
            }
        }
    }
    func testLegacyArchiveMemoryWithoutProvenanceRemainsUnverified() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","content":"旧版记忆","createdAt":0}"#
        let memory = try JSONDecoder().decode(SadanMemory.self, from: Data(json.utf8))

        XCTAssertEqual(memory.source, .legacyUnverified)
    }

    func testLegacyPersistenceSnapshotWithoutProvenanceRemainsUnverified() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000002","content":"旧版快照","createdAt":"2026-12-04T10:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let memory = try decoder.decode(MemoryDTO.self, from: Data(json.utf8))

        XCTAssertEqual(memory.source, .legacyUnverified)
    }

    func testOnlyExplicitLocalSearchCommandsAreParsed() {
        let memoryRequest = LocalTaskCommand.parse("本地搜索记忆：黑紫色")
        XCTAssertEqual(memoryRequest?.scope, .memories)
        XCTAssertEqual(memoryRequest?.query, "黑紫色")

        let conversationRequest = LocalTaskCommand.parse("搜索本地对话:任务执行")
        XCTAssertEqual(conversationRequest?.scope, .conversation)
        XCTAssertEqual(conversationRequest?.query, "任务执行")

        XCTAssertNil(LocalTaskCommand.parse("帮我找找我们聊过的黑紫色"))
    }

    func testOrchestratorRequiresExplicitReadPermission() async throws {
        try await MainActor.run {
            let orchestrator = LocalTaskOrchestrator()
            let request = LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5)

            XCTAssertThrowsError(
                try orchestrator.execute(
                    request,
                    messages: [],
                    memories: [],
                    grantedPermissions: []
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskOrchestrationError, .permissionDenied)
            }
        }
    }

    func testOrchestratorEnforcesExecutionBudgetBeforeCallingTool() async throws {
        try await MainActor.run {
            let orchestrator = LocalTaskOrchestrator()
            let request = LocalTaskRequest(scope: .conversation, query: "任务执行", maximumResults: 3)
            let budget = LocalTaskExecutionBudget(
                maximumSteps: 1,
                maximumResults: 2,
                maximumQueryCharacters: 120
            )

            XCTAssertThrowsError(
                try orchestrator.execute(
                    request,
                    messages: [],
                    memories: [],
                    grantedPermissions: [.readLocalArchive],
                    budget: budget
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskOrchestrationError, .resultBudgetExceeded)
            }
        }
    }

    func testPlannerCreatesOnlyOneAllowlistedReadOnlyStep() async {
        await MainActor.run {
            let orchestrator = LocalTaskOrchestrator()
            let memoryRequest = LocalTaskRequest(scope: .memories, query: "记忆", maximumResults: 5)
            let conversationRequest = LocalTaskRequest(scope: .conversation, query: "对话", maximumResults: 5)

            let memoryPlan = orchestrator.plan(for: memoryRequest)
            let conversationPlan = orchestrator.plan(for: conversationRequest)

            XCTAssertEqual(memoryPlan.steps.count, 1)
            XCTAssertEqual(memoryPlan.steps.first?.tool, .searchMemories)
            XCTAssertEqual(memoryPlan.requiredPermissions, [.readLocalArchive])
            XCTAssertEqual(conversationPlan.steps.count, 1)
            XCTAssertEqual(conversationPlan.steps.first?.tool, .searchConversation)
        }
    }

    func testOrchestratorExecutesExplicitLocalSearchWithinBudget() async throws {
        try await MainActor.run {
            let orchestrator = LocalTaskOrchestrator()
            let memory = SadanMemory(content: "用户确认的黑紫色主题", source: .userConfirmed)
            let request = LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5)

            let result = try orchestrator.execute(
                request,
                messages: [],
                memories: [memory],
                grantedPermissions: [.readLocalArchive]
            )

            XCTAssertEqual(result.totalMatches, 1)
            XCTAssertEqual(result.matches.first?.content, memory.content)
        }
    }

    func testOrchestratorRejectsInvalidToolOutput() async throws {
        try await MainActor.run {
            let orchestrator = LocalTaskOrchestrator(executor: InvalidLocalTaskExecutor())
            let request = LocalTaskRequest(scope: .memories, query: "黑紫色", maximumResults: 5)

            XCTAssertThrowsError(
                try orchestrator.execute(
                    request,
                    messages: [],
                    memories: [],
                    grantedPermissions: [.readLocalArchive]
                )
            ) { error in
                XCTAssertEqual(error as? LocalTaskOrchestrationError, .invalidToolResult)
            }
        }
    }


    func testSearchCountsAllMatchesButRetainsOnlyNewestRequestedResults() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            let memories = (0..<40).map { index in
                SadanMemory(
                    id: UUID(),
                    content: "任务记录编号 \(index)",
                    createdAt: Date(timeIntervalSince1970: TimeInterval(index)),
                    source: .userConfirmed
                )
            }

            let result = try executor.execute(
                LocalTaskRequest(scope: .memories, query: "任务记录", maximumResults: 2),
                messages: [],
                memories: memories
            )

            XCTAssertEqual(result.totalMatches, 40)
            XCTAssertEqual(result.matches.count, 2)
            XCTAssertEqual(result.matches.map(\.content), [
                "任务记录编号 39",
                "任务记录编号 38"
            ])
        }
    }

    func testEqualTimestampsUseStableNewestArchiveOrder() async throws {
        try await MainActor.run {
            let executor = LocalTaskExecutor()
            let timestamp = Date(timeIntervalSince1970: 1_710_000_000)
            let memories = ["第一条任务", "第二条任务", "第三条任务"].map { content in
                SadanMemory(
                    id: UUID(),
                    content: content,
                    createdAt: timestamp,
                    source: .userConfirmed
                )
            }

            let result = try executor.execute(
                LocalTaskRequest(scope: .memories, query: "任务", maximumResults: 3),
                messages: [],
                memories: memories
            )

            XCTAssertEqual(result.matches.map(\.content), [
                "第三条任务",
                "第二条任务",
                "第一条任务"
            ])
        }
    }
}


@MainActor
private final class InvalidLocalTaskExecutor: ToolExecuting {
    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) throws -> LocalTaskResult {
        LocalTaskResult(
            scope: .conversation,
            query: "unexpected",
            matches: [],
            totalMatches: 0
        )
    }
}
