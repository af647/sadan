import Foundation

/// The first local task tools are deliberately read-only. They operate only on
/// data already stored by Sadan and never access the network or external apps.
enum LocalTaskScope: String, Sendable, Equatable {
    case memories
    case conversation

    var displayName: String {
        switch self {
        case .memories: return "本地记忆"
        case .conversation: return "本地对话"
        }
    }
}

struct LocalTaskRequest: Sendable, Equatable {
    let scope: LocalTaskScope
    let query: String
    let maximumResults: Int
}

/// Parses only explicit command prefixes. Ordinary conversation is never
/// promoted into a tool call by guessing the user's intent.
enum LocalTaskCommand {
    private static let commands: [(prefix: String, scope: LocalTaskScope)] = [
        ("本地搜索记忆：", .memories),
        ("本地搜索记忆:", .memories),
        ("搜索本地记忆：", .memories),
        ("搜索本地记忆:", .memories),
        ("本地搜索对话：", .conversation),
        ("本地搜索对话:", .conversation),
        ("搜索本地对话：", .conversation),
        ("搜索本地对话:", .conversation)
    ]

    static func parse(_ message: String, maximumResults: Int = 5) -> LocalTaskRequest? {
        guard let command = commands.first(where: { message.hasPrefix($0.prefix) }) else {
            return nil
        }
        return LocalTaskRequest(
            scope: command.scope,
            query: String(message.dropFirst(command.prefix.count)),
            maximumResults: maximumResults
        )
    }
}

struct LocalTaskMatch {
    let date: Date?
    let content: String
    let sourceLabel: String?
}

struct LocalTaskResult {
    let scope: LocalTaskScope
    let query: String
    let matches: [LocalTaskMatch]
    let totalMatches: Int

    var formattedSummary: String {
        guard !matches.isEmpty else {
            return "我在\(scope.displayName)中没有找到“\(query)”的匹配内容。"
        }

        let lines = matches.enumerated().map { index, match in
            let date = match.date.map {
                $0.formatted(date: .abbreviated, time: .shortened)
            } ?? "日期未知"
            let source = match.sourceLabel.map { " · \($0)" } ?? ""
            return "\(index + 1). [\(date)\(source)] \(match.content)"
        }
        let suffix = totalMatches > matches.count
            ? "\n\n还有 \(totalMatches - matches.count) 条匹配记录未显示。"
            : ""
        return "在\(scope.displayName)中找到 \(totalMatches) 条与“\(query)”相关的记录：\n\n"
            + lines.joined(separator: "\n")
            + suffix
    }
}

/// A narrow execution contract that can later host independently testable tools.
@MainActor
protocol ToolExecuting {
    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) throws -> LocalTaskResult
}

enum LocalTaskError: LocalizedError, Equatable {
    case emptyQuery
    case queryTooLong
    case invalidResultLimit

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            return "搜索内容不能为空。"
        case .queryTooLong:
            return "搜索内容不能超过 120 个字符。"
        case .invalidResultLimit:
            return "结果数量超出允许范围。"
        }
    }
}

/// Permission-bounded local executor. It has no network client and exposes no
/// write/delete operation; only explicitly requested local searches are allowed.
@MainActor
final class LocalTaskExecutor: ToolExecuting {
    private let maximumQueryCharacters = 120
    private let maximumResults = 10
    private let maximumMatchCharacters = 600

    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) throws -> LocalTaskResult {
        let query = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw LocalTaskError.emptyQuery }
        guard query.count <= maximumQueryCharacters else { throw LocalTaskError.queryTooLong }
        guard (1...maximumResults).contains(request.maximumResults) else {
            throw LocalTaskError.invalidResultLimit
        }

        let matches: [LocalTaskMatch]
        switch request.scope {
        case .memories:
            matches = memories
                .filter { $0.content.localizedCaseInsensitiveContains(query) }
                .sorted { $0.createdAt > $1.createdAt }
                .map {
                    LocalTaskMatch(
                        date: $0.createdAt,
                        content: Self.bounded($0.content, limit: maximumMatchCharacters),
                        sourceLabel: $0.source.displayLabel
                    )
                }
        case .conversation:
            matches = messages
                .filter { $0.content.localizedCaseInsensitiveContains(query) }
                .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
                .map {
                    LocalTaskMatch(
                        date: $0.createdAt,
                        content: Self.bounded($0.content, limit: maximumMatchCharacters),
                        sourceLabel: $0.role == .user ? "用户" : "Sadan"
                    )
                }
        }

        return LocalTaskResult(
            scope: request.scope,
            query: query,
            matches: Array(matches.prefix(request.maximumResults)),
            totalMatches: matches.count
        )
    }

    private static func bounded(_ value: String, limit: Int) -> String {
        guard value.count > limit else { return value }
        return String(value.prefix(limit)) + "…"
    }
}
