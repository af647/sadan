import Foundation

/// Deterministic, fully local retrieval for the small personal-memory archive.
/// Chinese text is matched with character bigrams; Latin text is matched by words.
enum MemoryRetriever {
    static func context(
        from memories: [SadanMemory],
        for query: String,
        limit: Int = 6,
        maximumCharacters: Int = 1_800
    ) -> String {
        guard !memories.isEmpty, limit > 0, maximumCharacters > 0 else { return "" }

        let queryTerms = terms(in: query)
        guard !queryTerms.isEmpty else { return "" }

        let now = Date()
        let ranked: [(memory: SadanMemory, score: Double)] = memories.map { memory in
            let memoryTerms = terms(in: memory.content)
            guard !memoryTerms.isEmpty else { return (memory, 0) }

            let overlap = queryTerms.intersection(memoryTerms)
            let coverage = Double(overlap.count) / Double(queryTerms.count)
            let precision = Double(overlap.count) / Double(memoryTerms.count)
            let ageDays = max(0, now.timeIntervalSince(memory.createdAt) / 86_400)
            let recency = exp(-ageDays / 180.0)

            // Relevance dominates recency so an old, useful fact beats a new,
            // unrelated one. Precision limits accidental matches on generic terms.
            let score = coverage * 0.72 + precision * 0.18 + recency * 0.10
            return (memory, score)
        }
        .filter { $0.score >= 0.22 }
        .sorted {
            if $0.score == $1.score { return $0.memory.createdAt > $1.memory.createdAt }
            return $0.score > $1.score
        }

        var selected: [String] = []
        var seenContent = Set<String>()
        var usedCharacters = 0
        for item in ranked {
            guard selected.count < limit else { break }
            let normalizedContent = item.memory.content
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                         locale: Locale(identifier: "zh-Hans"))
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            guard seenContent.insert(normalizedContent).inserted else { continue }
            let line = "• [\(item.memory.source.contextLabel)] \(item.memory.content)"
            let separatorCount = selected.isEmpty ? 0 : 1
            guard usedCharacters + line.count + separatorCount <= maximumCharacters else {
                continue
            }
            selected.append(line)
            usedCharacters += line.count + separatorCount
        }
        return selected.joined(separator: "\n")
    }

    private static func terms(in text: String) -> Set<String> {
        let normalized = text.lowercased()
        let scalars = Array(normalized.unicodeScalars)
        var result = Set<String>()
        var latinWord = String()
        let latinStopwords: Set<String> = [
            "the", "and", "for", "with", "you", "your", "are", "was",
            "were", "that", "this", "have", "has", "had", "but", "not",
            "from", "they", "them", "then", "than", "what", "when",
            "where", "who", "why", "how", "can", "could", "would",
            "should", "will", "just", "into", "about", "there", "here"
        ]

        func flushLatinWord() {
            if latinWord.count > 1, !latinStopwords.contains(latinWord) {
                result.insert(latinWord)
            }
            latinWord = ""
        }

        let stopwords: Set<String> = [
            "的", "了", "是", "我", "你", "他", "她", "它", "和", "与",
            "在", "有", "就", "都", "也", "而", "但", "吗", "呢", "啊",
            "吧", "呀", "这", "那", "一个", "什么", "怎么", "可以",
            "我的", "你的", "他的", "她的", "我们的", "你们", "他们",
            "这个", "那个", "因为", "所以", "如果", "但是", "然后",
            "现在", "今天", "明天", "不是", "没有", "还是", "已经",
            "时候", "东西", "这样", "那样", "自己", "一些"
        ]
        var chineseRun: [String] = []
        func flushChineseRun() {
            guard !chineseRun.isEmpty else { return }
            if chineseRun.count == 1 {
                // Ignore isolated Chinese characters; they are usually grammatical noise.
            } else {
                for index in 0..<(chineseRun.count - 1) {
                    let bigram = chineseRun[index] + chineseRun[index + 1]
                    if !stopwords.contains(bigram) { result.insert(bigram) }
                }
            }
            chineseRun.removeAll(keepingCapacity: true)
        }

        for scalar in scalars {
            let value = scalar.value
            if (0x3400...0x9fff).contains(value) {
                flushLatinWord()
                chineseRun.append(String(scalar))
            } else if CharacterSet.alphanumerics.contains(scalar) {
                flushChineseRun()
                latinWord.unicodeScalars.append(scalar)
            } else {
                flushLatinWord()
                flushChineseRun()
            }
        }
        flushLatinWord()
        flushChineseRun()
        return result
    }
}
