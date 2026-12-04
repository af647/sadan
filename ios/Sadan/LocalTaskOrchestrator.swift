import Foundation

enum LocalTaskPermission: String, Hashable, Sendable {
    case readLocalArchive
}

enum LocalTaskTool: String, Sendable, Equatable {
    case searchMemories
    case searchConversation
    case searchAll
}

struct LocalTaskStep: Sendable, Equatable {
    let tool: LocalTaskTool
    let request: LocalTaskRequest
}

struct LocalTaskPlan: Sendable, Equatable {
    let steps: [LocalTaskStep]
    let requiredPermissions: Set<LocalTaskPermission>
}

struct LocalTaskExecutionBudget: Sendable, Equatable {
    let maximumSteps: Int
    let maximumResults: Int
    let maximumQueryCharacters: Int

    static let interactive = LocalTaskExecutionBudget(
        maximumSteps: 1,
        maximumResults: 5,
        maximumQueryCharacters: 120
    )
}

enum LocalTaskOrchestrationError: LocalizedError, Equatable {
    case permissionDenied
    case stepBudgetExceeded
    case resultBudgetExceeded
    case invalidBudget
    case invalidToolResult

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "当前任务没有获得读取本地记录的权限。"
        case .stepBudgetExceeded:
            return "任务步骤超出本次执行预算。"
        case .resultBudgetExceeded:
            return "任务查询超出本次执行预算。"
        case .invalidBudget:
            return "任务执行预算无效。"
        case .invalidToolResult:
            return "本地工具返回了不符合约定的结果，已停止后续处理。"
        }
    }
}

/// A deterministic planner for explicitly requested local tasks.
/// It currently emits exactly one allowlisted read-only step; it does not
/// infer tools from natural language or claim to support multi-step plans.
struct LocalTaskOrchestrator: Sendable {
    private let executor: any ToolExecuting

    init(executor: any ToolExecuting = LocalTaskExecutor()) {
        self.executor = executor
    }

    func plan(for request: LocalTaskRequest) -> LocalTaskPlan {
        let tool: LocalTaskTool
        switch request.scope {
        case .memories:
            tool = .searchMemories
        case .conversation:
            tool = .searchConversation
        case .all:
            tool = .searchAll
        }

        return LocalTaskPlan(
            steps: [LocalTaskStep(tool: tool, request: request)],
            requiredPermissions: [.readLocalArchive]
        )
    }

    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory],
        grantedPermissions: Set<LocalTaskPermission>,
        budget: LocalTaskExecutionBudget = .interactive
    ) async throws -> LocalTaskResult {
        guard budget.maximumSteps > 0,
              budget.maximumResults > 0,
              budget.maximumQueryCharacters > 0 else {
            throw LocalTaskOrchestrationError.invalidBudget
        }

        let taskPlan = plan(for: request)
        guard taskPlan.steps.count <= budget.maximumSteps else {
            throw LocalTaskOrchestrationError.stepBudgetExceeded
        }
        guard taskPlan.requiredPermissions.isSubset(of: grantedPermissions) else {
            throw LocalTaskOrchestrationError.permissionDenied
        }

        let normalizedQuery = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedQuery.count <= budget.maximumQueryCharacters,
              (1...budget.maximumResults).contains(request.maximumResults) else {
            throw LocalTaskOrchestrationError.resultBudgetExceeded
        }

        guard let step = taskPlan.steps.first else {
            throw LocalTaskOrchestrationError.stepBudgetExceeded
        }
        let result = try await executor.execute(
            step.request,
            messages: messages,
            memories: memories
        )

        // Verify the tool contract before the result is allowed into chat history.
        guard result.scope == request.scope,
              result.query == normalizedQuery,
              result.matches.count <= request.maximumResults,
              result.totalMatches >= result.matches.count else {
            throw LocalTaskOrchestrationError.invalidToolResult
        }
        return result
    }
}
