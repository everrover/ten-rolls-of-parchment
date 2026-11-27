import Foundation

/// "Ask AI" chat from the Search tab: questions about your own entries, answered from a context that fits the model's
/// window. Mirror of `src/ask.js`. Nothing is sent until you ask.
///
/// Scope: with no filters, the last 7 days and at most 24 entries (whichever is less). Filters written in the question
/// widen or narrow it: "last 3 months", "this year", "in 2025", "yesterday", mood:great, weather:rainy, place:Lisbon, #tags.
/// Context: the newest entries in full, then older ones through their weekly or daily summaries or their AI notes.
enum Ask {
    static let serverBudget = 8000      // characters of journal context for a server model when its size is unknown
    static let deviceBudget = 2500      // the Apple on-device model has a ~4K-token context
    static let entryLimit = 1200        // characters per entry shown in full
    static let defaultDays = 7, defaultEntries = 24
    static let questionLimit = 1000
    private static let answerKeep = 800, historyShare = 0.25, fullShare = 0.6
    private static let unitDays = ["day": 1, "week": 7, "month": 30, "year": 365]

    struct Filters: Equatable {
        var from: String?, to: String?, range = ""
        var moods: [Int] = [], weather: [String] = [], place = "", tags: [String] = []
        var hasAttributes: Bool { !moods.isEmpty || !weather.isEmpty || !place.isEmpty || !tags.isEmpty }
        var isDefault: Bool { range.isEmpty && !hasAttributes }
    }
    struct Coverage: Equatable { var entries = 0, full = 0, notes = 0, days = 0, weeks = 0, omitted = 0 }
    struct Context { var blocks: [String]; var sources: [Entry]; var coverage: Coverage; var used: Int }
    struct Turn: Equatable { var question: String; var answer: String }
    struct Answer: Equatable { var question: String; var text: String; var model: String; var scope: String; var coverage: Coverage; var entries: [Entry] }

    /// Context size in characters: the setting, or from the model's context (≈4 characters a token, half kept for the reply).
    static func budget(_ setting: Int, maxContext: Int?, onDevice: Bool = false) -> Int {
        if setting > 0 { return setting }
        if onDevice { return deviceBudget }
        if let maxContext, maxContext > 0 { return max(deviceBudget, min(32000, maxContext * 2)) }
        return serverBudget
    }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let match = regex(pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    /// Reads filters out of a question. `key:value` filters are removed from the text; range words and #tags stay.
    static func parse(_ question: String, today: String) -> (question: String, filters: Filters) {
        var filters = Filters()
        var text = question
        let pattern = regex(#"(^|\s)(mood|weather|place):(?:"([^"]*)"|(\S+))"#)
        let found = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var replacements: [(Range<String.Index>, String)] = []
        for match in found {
            let part = { (index: Int) in Range(match.range(at: index), in: text).map { String(text[$0]) } }
            let key = (part(2) ?? "").lowercased()
            let raw = part(3) ?? (part(4) ?? "").replacingOccurrences(of: #"[?.!;:]+$"#, with: "", options: .regularExpression)
            if key == "place" { filters.place = Domain.normalize(raw) }
            else {
                for value in raw.components(separatedBy: ",").map(Domain.normalize).filter({ !$0.isEmpty }) {
                    if key == "mood", let mood = Mood.allCases.first(where: { String($0.rawValue) == value || Domain.normalize($0.label) == value }), !filters.moods.contains(mood.rawValue) {
                        filters.moods.append(mood.rawValue)
                    }
                    if key == "weather", let weather = Weather.allCases.first(where: { $0.rawValue == value || Domain.normalize($0.label) == value || $0.rawValue.hasPrefix(value) }),
                       !filters.weather.contains(weather.rawValue) { filters.weather.append(weather.rawValue) }
                }
            }
            if let whole = Range(match.range, in: text) { replacements.append((whole, part(1) ?? "")) }
        }
        for (range, value) in replacements.reversed() { text.replaceSubrange(range, with: value) }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        filters.tags = Domain.extractTags(text)
        let lower = Domain.normalize(text)
        if let match = groups(#"\b(?:last|past|previous)\s+(\d{1,3})\s+(day|week|month|year)s?\b"#, lower) ?? groups(#"\b(?:last|past|previous)\s+()(day|week|month|year)\b"#, lower) {
            let count = max(1, Int(match[1]) ?? 1), unit = match[2]
            filters.from = Domain.addDays(today, -(count * unitDays[unit]!) + 1); filters.to = today
            filters.range = "last \(count == 1 ? "" : "\(count) ")\(unit)\(count == 1 ? "" : "s")"
        } else if let match = groups(#"\bthis\s+(week|month|year)\b"#, lower) {
            filters.from = match[1] == "week" ? Domain.weekStart(today) : match[1] == "month" ? "\(today.prefix(7))-01" : "\(today.prefix(4))-01-01"
            filters.to = today; filters.range = "this \(match[1])"
        } else if groups(#"\byesterday\b"#, lower) != nil {
            let day = Domain.addDays(today, -1)
            filters.from = day; filters.to = day; filters.range = "yesterday"
        } else if groups(#"\btoday\b"#, lower) != nil {
            filters.from = today; filters.to = today; filters.range = "today"
        } else if let match = groups(#"\b(?:in|during)\s+((?:19|20)\d{2})\b"#, lower) {
            filters.from = "\(match[1])-01-01"; filters.to = "\(match[1])-12-31"; filters.range = match[1]
        } else if groups(#"\b(?:ever|all time|always)\b"#, lower) != nil {
            filters.range = "all time"
        }
        return (text, filters)
    }

    /// Follow-up questions keep the conversation's scope (see followUpFilters in src/ask.js).
    static func followUp(_ filters: Filters, previous: Filters?) -> Filters {
        guard let previous else { return filters }
        if filters.isDefault { return previous }
        if filters.range.isEmpty && !previous.range.isEmpty {
            var next = filters
            next.from = previous.from; next.to = previous.to; next.range = previous.range
            return next
        }
        return filters
    }

    /// "Last 3 months · mood: great · rainy · Lisbon · #travel" (or the default scope).
    static func scopeLabel(_ filters: Filters) -> String {
        var parts = [filters.range.isEmpty ? (filters.isDefault ? "Last \(defaultDays) days (up to \(defaultEntries) entries)" : "All time")
                                           : filters.range.prefix(1).uppercased() + filters.range.dropFirst()]
        if !filters.moods.isEmpty { parts.append("mood: " + filters.moods.compactMap { Mood(rawValue: $0)?.label.lowercased() }.joined(separator: ", ")) }
        if !filters.weather.isEmpty { parts.append(filters.weather.compactMap { Weather(rawValue: $0)?.label.lowercased() }.joined(separator: ", ")) }
        if !filters.place.isEmpty { parts.append(filters.place) }
        parts += filters.tags.map { "#\($0)" }
        return parts.joined(separator: " · ")
    }

    static func matches(_ entry: Entry, _ filters: Filters) -> Bool {
        (filters.from.map { entry.day >= $0 } ?? true) && (filters.to.map { entry.day <= $0 } ?? true)
            && (filters.moods.isEmpty || entry.mood.map(filters.moods.contains) == true)
            && (filters.weather.isEmpty || entry.weather.map(filters.weather.contains) == true)
            && (filters.place.isEmpty || Domain.normalize(entry.place ?? "").contains(filters.place))
            && filters.tags.allSatisfy(entry.tags.contains)
    }

    /// The entries a question is about, newest first.
    static func scope(_ entries: [Entry], _ filters: Filters, today: String) -> [Entry] {
        let live = Summaries.live(entries).filter { $0.day <= today }.sorted(by: Domain.ordered)
        if filters.isDefault { return Array(live.filter { $0.day >= Domain.addDays(today, -(defaultDays - 1)) }.prefix(defaultEntries)) }
        return live.filter { matches($0, filters) }
    }

    private static func excerpt(_ body: String, _ limit: Int) -> String { let text = Domain.caption(body, limit: limit); return text.more ? text.text + "…" : text.text }
    private static func mediaLine(_ note: EntryNote?) -> String {
        let described = (note?.media ?? []).filter(\.described)
        return described.isEmpty ? "" : "\nMedia: " + described.map(\.text).joined(separator: " ")
    }
    static func fullBlock(_ entry: Entry, _ note: EntryNote?) -> String {
        let text = excerpt(entry.body, entryLimit)
        return "[\(Summaries.entryHeader(entry))]\n\(text.isEmpty ? "(photos only)" : text)\(mediaLine(note))"
    }
    static func noteBlock(_ entry: Entry, _ note: EntryNote?) -> String {
        let text = (note?.summary).flatMap { $0.isEmpty ? nil : $0 } ?? excerpt(entry.body, 240)
        return "[\(Summaries.entryHeader(entry)) · AI note]\n\(text.isEmpty ? "(photos only)" : text)\(mediaLine(note))"
    }

    /// The journal context for a question within `budget` characters (see askContext in src/ask.js).
    static func context(entries: [Entry], notes: [String: EntryNote], summaries: [PeriodSummary], filters: Filters, today: String, budget: Int) -> Context {
        let entries = scope(entries, filters, today: today)
        var blocks: [String] = [], sources: [Entry] = [], coverage = Coverage(entries: entries.count), used = 0, index = 0
        while index < entries.count {
            let block = fullBlock(entries[index], notes[entries[index].id])
            if Double(used + block.count) > Double(budget) * fullShare && !blocks.isEmpty { break }
            blocks.append(block); used += block.count; coverage.full += 1; sources.append(entries[index]); index += 1
        }
        let rest = Array(entries[index...])
        var done = Set<String>()
        let byKey = Dictionary(summaries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let inRange = { (start: String, end: String) in (filters.from.map { start >= $0 } ?? true) && (filters.to.map { end <= $0 } ?? true) }
        for entry in rest where !done.contains(entry.id) {
            var covered = [entry], block: String, kind = "notes"
            let week = filters.hasAttributes ? nil : byKey["week:\(Domain.weekStart(entry.day))"]
            let day = filters.hasAttributes ? nil : byKey["day:\(entry.day)"]
            if let week, inRange(week.start, week.end) {
                covered = rest.filter { Domain.weekStart($0.day) == week.start }
                block = "[Week of \(Domain.formatDay(week.start, weekday: false)) · weekly summary of \(covered.count) entr\(covered.count == 1 ? "y" : "ies")]\n\(week.text)"
                kind = "weeks"
            } else if let day, inRange(day.start, day.end) {
                covered = rest.filter { $0.day == entry.day }
                block = "[\(Domain.formatDay(day.start)) · daily summary of \(covered.count) entr\(covered.count == 1 ? "y" : "ies")]\n\(day.text)"
                kind = "days"
            } else { block = noteBlock(entry, notes[entry.id]) }
            covered.forEach { done.insert($0.id) }
            if used + block.count > budget { coverage.omitted += covered.count; continue }
            blocks.append(block); used += block.count; sources += covered
            switch kind { case "weeks": coverage.weeks += 1; case "days": coverage.days += 1; default: coverage.notes += 1 }
        }
        return Context(blocks: blocks, sources: sources.sorted(by: Domain.ordered), coverage: coverage, used: used)
    }

    /// The most recent turns that fit `budget` characters, oldest first.
    static func historyText(_ history: [Turn], budget: Int) -> String {
        var turns: [String] = [], used = 0
        for turn in history.reversed() {
            let text = "User: \(turn.question.prefix(questionLimit))\nAssistant: \(excerpt(turn.answer, answerKeep))"
            if used + text.count > budget { break }
            turns.insert(text, at: 0); used += text.count
        }
        return turns.joined(separator: "\n\n")
    }

    static func prompt(_ context: Context, question: String, scope: String, history: [Turn] = [], budget: Int = serverBudget) -> String {
        let past = historyText(history, budget: Int(Double(budget) * historyShare))
        let count = context.coverage.entries
        return ["Journal context (newest first; older periods may be summaries):\n\n" + (context.blocks.isEmpty ? "(no entries in this scope)" : context.blocks.joined(separator: "\n\n---\n\n")),
                "Scope: \(scope) · \(count) entr\(count == 1 ? "y" : "ies")\(context.coverage.omitted > 0 ? ", \(context.coverage.omitted) left out to fit" : "").",
                past.isEmpty ? "" : "Conversation so far:\n\(past)",
                "Question: \(question.trimmingCharacters(in: .whitespacesAndNewlines))"].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Asks the chosen model (server, or the Apple on-device model when it is chosen or no server is set).
    static func ask(_ question: String, history: [Turn], store: Store, journalId: String, settings: Settings, today: String = Domain.localDay()) async throws -> Answer {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= questionLimit else { throw AppError(400, "Ask a question of at most 1,000 characters.") }
        let onDevice = OnDeviceModel.isSelected(settings.modelId) || (settings.modelUrl.isEmpty && OnDeviceModel.isReady)
        guard !settings.modelUrl.isEmpty || onDevice else {
            throw AppError(400, "Connect your local model (or turn on Apple Intelligence) in Settings to ask questions.")
        }
        let model = try await ModelClient.resolve(settings)
        let size = budget(settings.askBudget, maxContext: model.maxContext, onDevice: model.isOnDevice)
        let own = parse(text, today: today)
        let previous = history.reduce(nil as Filters?) { scope, turn in followUp(parse(turn.question, today: today).filters, previous: scope) }
        let filters = followUp(own.filters, previous: previous)
        let context = context(entries: try store.entries(journal: journalId), notes: try store.notes(journal: journalId), summaries: try store.summaries(journal: journalId),
                              filters: filters, today: today, budget: size)
        let scope = scopeLabel(filters)
        let result = try await ModelClient.complete(settings, system: settings.askSystem,
                                                    prompt: prompt(context, question: own.question.isEmpty ? text : own.question, scope: scope, history: history, budget: size), model: model)
        return Answer(question: text, text: result.reply, model: result.modelUsed, scope: scope, coverage: context.coverage, entries: context.sources)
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
