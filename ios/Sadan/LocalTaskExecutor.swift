import Foundation

/// The first local task tools are deliberately read-only. They operate only on
/// data already stored by Sadan and never access the network or external apps.
enum LocalTaskScope: String, Sendable, Equatable {
    case memories
    case conversation
    case all

    var displayName: String {
        switch self {
        case .memories: return "本地记忆"
        case .conversation: return "本地对话"
        case .all: return "本地记忆与对话"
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
        ("搜索本地对话:", .conversation),
        ("本地搜索全部：", .all),
        ("本地搜索全部:", .all),
        ("搜索本地全部：", .all),
        ("搜索本地全部:", .all)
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

    /// The caller has already appended the explicit search command to the transcript.
    /// Exclude that final row so a conversation search cannot return its own request.
    static func historySnapshot(from messages: [ChatMessage]) -> [ChatMessage] {
        Array(messages.dropLast())
    }
}

struct LocalTaskMatch: Sendable, Equatable {
    let date: Date?
    let content: String
    let sourceLabel: String?
}

struct LocalTaskResult: Sendable, Equatable {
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
protocol ToolExecuting: Sendable {
    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) async throws -> LocalTaskResult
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
actor LocalTaskExecutor: ToolExecuting {
    private let maximumQueryCharacters = 120
    private let maximumResults = 10
    private let maximumMatchCharacters = 600

    func execute(
        _ request: LocalTaskRequest,
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) async throws -> LocalTaskResult {
        try Task.checkCancellation()
        let query = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw LocalTaskError.emptyQuery }
        guard query.count <= maximumQueryCharacters else { throw LocalTaskError.queryTooLong }
        guard (1...maximumResults).contains(request.maximumResults) else {
            throw LocalTaskError.invalidResultLimit
        }

        var totalMatches = 0
        var newestCandidates: [Candidate] = []

        switch request.scope {
        case .memories:
            for (index, memory) in memories.enumerated() {
                if index.isMultiple(of: 64) { try Task.checkCancellation() }
                guard memory.content.localizedCaseInsensitiveContains(query) else { continue }
                totalMatches += 1
                Self.retainNewest(
                    Candidate(
                        date: memory.createdAt,
                        sourceIndex: index,
                        content: memory.content,
                        sourceLabel: memory.source.displayLabel
                    ),
                    in: &newestCandidates,
                    limit: request.maximumResults
                )
            }
        case .conversation:
            for (index, message) in messages.enumerated() {
                if index.isMultiple(of: 64) { try Task.checkCancellation() }
                guard message.content.localizedCaseInsensitiveContains(query) else { continue }
                totalMatches += 1
                Self.retainNewest(
                    Candidate(
                        date: message.createdAt,
                        sourceIndex: index,
                        content: message.content,
                        sourceLabel: message.role == .user ? "用户" : "Sadan"
                    ),
                    in: &newestCandidates,
                    limit: request.maximumResults
                )
            }
        case .all:
            // Use one deterministic index space across both collections so equal
            // timestamps have a stable order (memories follow conversation rows).
            for (index, memory) in memories.enumerated() {
                if index.isMultiple(of: 64) { try Task.checkCancellation() }
                guard memory.content.localizedCaseInsensitiveContains(query) else { continue }
                totalMatches += 1
                Self.retainNewest(
                    Candidate(
                        date: memory.createdAt,
                        sourceIndex: messages.count + index,
                        content: memory.content,
                        sourceLabel: memory.source.displayLabel
                    ),
                    in: &newestCandidates,
                    limit: request.maximumResults
                )
            }
            for (index, message) in messages.enumerated() {
                if index.isMultiple(of: 64) { try Task.checkCancellation() }
                guard message.content.localizedCaseInsensitiveContains(query) else { continue }
                totalMatches += 1
                Self.retainNewest(
                    Candidate(
                        date: message.createdAt,
                        sourceIndex: index,
                        content: message.content,
                        sourceLabel: message.role == .user ? "用户" : "Sadan"
                    ),
                    in: &newestCandidates,
                    limit: request.maximumResults
                )
            }
        }

        try Task.checkCancellation()
        let matches = newestCandidates
            .sorted(by: Self.isNewer)
            .map {
                LocalTaskMatch(
                    date: $0.date,
                    content: Self.bounded($0.content, limit: maximumMatchCharacters),
                    sourceLabel: $0.sourceLabel
                )
            }

        return LocalTaskResult(
            scope: request.scope,
            query: query,
            matches: matches,
            totalMatches: totalMatches
        )
    }

    private struct Candidate {
        let date: Date?
        let sourceIndex: Int
        let content: String
        let sourceLabel: String?
    }

    /// Keep only the newest N candidates while counting every match.
    /// The source index makes equal timestamps deterministic (later archive
    /// entries appear first), without sorting or materializing the full result set.
    private static func retainNewest(
        _ candidate: Candidate,
        in candidates: inout [Candidate],
        limit: Int
    ) {
        candidates.append(candidate)
        candidates.sort(by: isNewer)
        if candidates.count > limit {
            candidates.removeLast()
        }
    }

    private static func isNewer(_ lhs: Candidate, than rhs: Candidate) -> Bool {
        let leftDate = lhs.date ?? .distantPast
        let rightDate = rhs.date ?? .distantPast
        if leftDate != rightDate {
            return leftDate > rightDate
        }
        return lhs.sourceIndex > rhs.sourceIndex
    }

    private static func bounded(_ value: String, limit: Int) -> String {
        guard value.count > limit else { return value }
        return String(value.prefix(limit)) + "…"
    }
}
