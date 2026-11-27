import Foundation

/// "Ask AI" from the search bar: answers a question about your own entries. Mirror of `src/ask.js`.
/// Nothing is sent until you ask.
enum Ask {
    static let serverBudget = 8000      // characters of journal text for a server model
    static let deviceBudget = 2500      // the Apple on-device model has a ~4K-token context
    static let entryLimit = 1200        // characters per entry
    private static let stop: Set<String> = ["the", "and", "for", "are", "was", "were", "what", "when", "where", "which", "who", "why", "how", "did", "does",
        "have", "has", "had", "with", "about", "from", "that", "this", "there", "they", "them", "you", "your", "can", "could", "would", "should", "into", "than",
        "then", "been", "being", "any", "all", "most", "more", "much", "many", "some", "tell", "show", "give", "find", "list", "write", "wrote", "journal",
        "entries", "entry"]

    /// Meaningful words of a question (3+ letters, no stop words) plus any #tags.
    static func terms(_ question: String) -> [String] {
        var seen: [String] = []
        for word in Domain.normalize(question).components(separatedBy: CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "#_-")).inverted)
        where word.count >= 3 && !stop.contains(word.hasPrefix("#") ? String(word.dropFirst()) : word) && !seen.contains(word) {
            seen.append(word)
        }
        return seen
    }

    private static func excerpt(_ entry: Entry) -> String {
        let text = Domain.caption(entry.body, limit: entryLimit)
        return text.more ? text.text + "…" : text.text
    }

    /// Entries that best match the question (most matching terms, then newest); with no matches, the newest entries.
    static func select(_ entries: [Entry], question: String, budget: Int = serverBudget) -> [Entry] {
        let live = entries.filter { !$0.archived && !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let words = terms(question)
        let scored = live.map { entry -> (entry: Entry, score: Int) in
            let text = Domain.normalize(entry.body + " " + entry.tags.map { "#\($0)" }.joined(separator: " "))
            return (entry, words.filter { text.contains($0) }.count)
        }
        let matching = scored.filter { $0.score > 0 }
        let ranked = (matching.isEmpty ? scored : matching).sorted { $0.score != $1.score ? $0.score > $1.score : Domain.ordered($0.entry, $1.entry) }
        var chosen: [Entry] = [], used = 0
        for item in ranked {
            let length = excerpt(item.entry).count
            if used + length > budget && !chosen.isEmpty { break }
            chosen.append(item.entry); used += length
        }
        return chosen.sorted(by: Domain.ordered)
    }

    static func prompt(_ selected: [Entry], question: String) -> String {
        let blocks = selected.map { entry -> String in
            let mood = Mood(rawValue: entry.mood ?? 0).map { " · mood: \($0.label.lowercased())" } ?? ""
            return "[\(Domain.formatDay(entry.day))\(mood)]\n\(excerpt(entry))"
        }
        return "Journal entries (newest first):\n\n\(blocks.isEmpty ? "(no entries yet)" : blocks.joined(separator: "\n\n---\n\n"))\n\nQuestion: \(question.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    struct Answer: Equatable { var question: String; var text: String; var model: String; var entries: [Entry] }

    /// Asks the chosen model (server, or the Apple on-device model when it is chosen or no server is set).
    static func ask(_ question: String, entries: [Entry], settings: Settings) async throws -> Answer {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 1000 else { throw AppError(400, "Ask a question of at most 1,000 characters.") }
        let onDevice = OnDeviceModel.isSelected(settings.modelId) || (settings.modelUrl.isEmpty && OnDeviceModel.isReady)
        guard !settings.modelUrl.isEmpty || onDevice else {
            throw AppError(400, "Connect your local model (or turn on Apple Intelligence) in Settings to ask questions.")
        }
        let used = select(entries, question: text, budget: onDevice ? deviceBudget : serverBudget)
        let result = try await ModelClient.complete(settings, system: settings.askSystem, prompt: prompt(used, question: text))
        return Answer(question: text, text: result.reply, model: result.modelUsed, entries: used)
    }
}

/// What the search text means: plain search, a writing prompt (/prompt), or a question (/ask … or ?…). Mirrors parseCommand.
enum SearchCommand: Equatable {
    case search(String), prompt, ask(String), menu

    init(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = value.lowercased()
        if lower == "/prompt" || lower.hasPrefix("/prompt ") { self = .prompt }
        else if lower == "/ask" || lower.hasPrefix("/ask ") { self = .ask(String(value.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)) }
        else if value.hasPrefix("?") { self = .ask(String(value.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)) }
        else if value.hasPrefix("/") { self = .menu }
        else { self = .search(value) }
    }
    var searchText: String { if case .search(let text) = self { return text }; return "" }
}
