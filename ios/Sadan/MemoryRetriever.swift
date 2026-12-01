import Foundation

/// Retrieves only memories that are likely to help with the current turn.
/// Kept deterministic and local: no network calls and no extra model pass.
enum MemoryRetriever {
    static func context(
        from memories: [SadanMemory],
        for query: String,
        limit: Int = 8
    ) -> String {
        guard !memories.isEmpty, limit > 0 else { return "" }

        let queryTerms = terms(in: query)
        let ranked = memories.map { memory -> (SadanMemory, Double) in
            let memoryTerms = terms(in: memory.content)
            let overlap = queryTerms.intersection(memoryTerms).count
            let relevance = queryTerms.isEmpty ? 0 : Double(overlap) / Double(queryTerms.count)
            let ageDays = max(0, Date().timeIntervalSince(memory.createdAt) / 86_400)
            let recency = 1.0 / (1.0 + ageDays / 45.0)
            return (memory, relevance * 0.85 + recency * 0.15)
        }
        .sorted { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0.createdAt > rhs.0.createdAt }
            return lhs.1 > rhs.1
        }

        let relevant = ranked.filter { $0.1 > 0.15 }.prefix(limit)
        let selected = relevant.isEmpty
            ? memories.sorted { $0.createdAt > $1.createdAt }.prefix(min(3, limit))
            : relevant.map(\.0)

        guard !selected.isEmpty else { return "" }
        return selected.map { "• \($0.content)" }.joined(separator: "\n")
    }

    private static func terms(in text: String) -> Set<String> {
        let scalars = Array(text.lowercased().unicodeScalars)
        let valid = scalars.filter {
            CharacterSet.alphanumerics.contains($0) ||
            CharacterSet(charactersIn: "\u{3400}"..."\u{9fff}").contains($0)
        }.map(String.init)

        guard valid.count > 1 else { return Set(valid) }
        var result = Set<String>()
        for index in 0..<(valid.count - 1) {
            result.insert(valid[index] + valid[index + 1])
        }
        result.formUnion(valid.filter { $0.count > 1 })
        return result
    }
}
