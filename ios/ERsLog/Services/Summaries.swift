import Foundation
import UIKit

/// Summaries: AI notes per entry, a summary per finished day, and a weekly summary posted to the feed.
/// Pure helpers mirror `src/summaries.js`; the runner mirrors `src/summarizer.js`.
enum Summaries {
    static let noteWindowDays = 14     // entries this recent get AI notes automatically (older ones on request)
    static let dayWindowDays = 14      // finished days this recent get a daily summary
    static let weekWindowDays = 28     // finished weeks ending this recently get a weekly summary
    static let textLimit = 2000
    static let photoLimit = 4 * 1024 * 1024

    enum Job: Equatable {
        case note(entryId: String)
        case day(String)
        case week(start: String, end: String)
        case drop(key: String, id: String)
    }

    static func live(_ entries: [Entry]) -> [Entry] {
        entries.filter { !$0.archived && (!$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.media.isEmpty) }
    }

    /// Fingerprint of everything a note is made from; a different value means the note is out of date.
    static func noteSource(_ entry: Entry) -> String {
        Domain.fnvHex([entry.body, entry.mood.map(String.init) ?? "", entry.place ?? "", entry.weather ?? "", entry.temperature.map(String.init) ?? "",
                       entry.media.map(\.id).joined(separator: ",")].joined(separator: "\u{1F}"))
    }
    /// Fingerprint of a set of entries (a day or a week).
    static func periodSource(_ entries: [Entry]) -> String {
        Domain.fnvHex(entries.sorted { $0.id < $1.id }.map { "\($0.id):\($0.updatedAt)" }.joined(separator: "|"))
    }

    /// Work that is due, oldest first within each kind. `summaries` is keyed `day:<day>` / `week:<monday>`.
    static func pendingWork(_ entries: [Entry], notes: [String: EntryNote], summaries: [String: PeriodSummary], today: String) -> [Job] {
        let list = live(entries).sorted { Domain.ordered($1, $0) }
        var jobs: [Job] = []
        for entry in list where entry.day <= today && entry.day >= Domain.addDays(today, -(noteWindowDays - 1)) && notes[entry.id]?.source != noteSource(entry) {
            jobs.append(.note(entryId: entry.id))
        }
        let byDay = Dictionary(grouping: list, by: \.day), byWeek = Dictionary(grouping: list) { Domain.weekStart($0.day) }
        for day in byDay.keys.sorted() where day < today && day >= Domain.addDays(today, -dayWindowDays) && summaries["day:\(day)"]?.source != periodSource(byDay[day]!) {
            jobs.append(.day(day))
        }
        for start in byWeek.keys.sorted() {
            let end = Domain.addDays(start, 6)
            if end < today && end >= Domain.addDays(today, -weekWindowDays) && summaries["week:\(start)"]?.source != periodSource(byWeek[start]!) {
                jobs.append(.week(start: start, end: end))
            }
        }
        for (key, summary) in summaries.sorted(by: { $0.key < $1.key }) where summary.period == "day" ? byDay[summary.start] == nil : byWeek[summary.start] == nil {
            jobs.append(.drop(key: key, id: summary.id))
        }
        return jobs
    }

    /// "Wednesday 25 November 2026 · mood: good · Lisbon · rainy 14°C"
    static func entryHeader(_ entry: Entry) -> String {
        let mood = Mood(rawValue: entry.mood ?? 0), weather = entry.weather.flatMap(Weather.init(rawValue:))
        return [Domain.formatDay(entry.day), mood.map { "mood: \($0.label.lowercased())" } ?? "", entry.place ?? "",
                weather.map { "\($0.label.lowercased())\(entry.temperature.map { " \($0)°C" } ?? "")" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func mediaLabel(_ item: MediaItem, _ index: Int) -> String {
        item.type == "video" ? "Video (\(Int((item.duration ?? 0).rounded())) s)" : "Photo \(index + 1)"
    }
    static func notePrompt(_ entry: Entry, mediaNotes: [NoteMedia]) -> String {
        let media = entry.media.enumerated().map { index, item in "- \(mediaLabel(item, index)): \(mediaNotes.first { $0.id == item.id }?.text ?? "not described")" }
        let text = Domain.caption(entry.body, limit: 4000).text
        return ["Journal entry (\(entryHeader(entry))):", text.isEmpty ? "(no text)" : text,
                media.isEmpty ? "" : "Media:\n" + media.joined(separator: "\n"),
                entry.tags.isEmpty ? "" : "Tags written in the entry: " + entry.tags.map { "#\($0)" }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
    static func mediaPrompt(_ entry: Entry, item: MediaItem, index: Int) -> String {
        let text = Domain.caption(entry.body, limit: 600).text
        return "\(mediaLabel(item, index)) from a journal entry on \(Domain.formatDay(entry.day)).\(text.isEmpty ? "" : " The entry says: \(text)")\n\nDescribe it."
    }

    private static func scalars(_ text: String, _ limit: Int) -> String { String(String.UnicodeScalarView(text.unicodeScalars.prefix(limit))) }

    /// Splits "Summary: … / Tags: a, b" (lenient: without labels the whole reply is the summary).
    static func parseNoteReply(_ reply: String) -> (summary: String, tags: [String]) {
        let tagLine = try! NSRegularExpression(pattern: #"^\s*\**\s*tags?\s*\**\s*:\s*\**\s*(.*)$"#, options: [.caseInsensitive])
        var tags: [String] = [], rest: [String] = []
        for line in reply.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let range = NSRange(line.startIndex..., in: line)
            if let match = tagLine.firstMatch(in: line, range: range), let value = Range(match.range(at: 1), in: line) {
                let parts = String(line[value]).replacingOccurrences(of: #"\s(?=#)"#, with: ",", options: .regularExpression)
                    .components(separatedBy: CharacterSet(charactersIn: ",;"))
                    .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression) }
                tags = Domain.parseTags(parts)
            } else { rest.append(line) }
        }
        var summary = rest.joined(separator: "\n")
        if let label = summary.range(of: #"(?im)^\s*\**\s*summary\s*\**\s*:\s*\**\s*"#, options: .regularExpression) { summary.removeSubrange(label) }
        summary = summary.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
        return (scalars(summary, 600), Array(tags.prefix(Domain.maxTags)))
    }

    /// What a day or week summary is made from: notes where they exist (shorter), the entry text otherwise.
    static func periodPrompt(kind: String, start: String, end: String, entries: [Entry], notes: [String: EntryNote], daySummaries: [PeriodSummary] = [], budget: Int = 6000) -> String {
        let items = entries.sorted(by: Domain.ordered)
        let head = kind == "day" ? "Journal entries from \(Domain.formatDay(start)):" : "Journal from \(Domain.formatDay(start)) to \(Domain.formatDay(end))."
        var parts = [head], used = head.count
        if kind == "week" && !daySummaries.isEmpty {
            let block = "Daily summaries:\n" + daySummaries.sorted { $0.start < $1.start }.map { "\(Domain.formatDay($0.start, year: false)): \($0.text)" }.joined(separator: "\n")
            parts.append(block); used += block.count
        }
        var lines: [String] = []
        for entry in items {
            let note = notes[entry.id]
            let caption = Domain.caption(entry.body, limit: kind == "day" ? 1200 : 500).text
            let text = (note?.summary).flatMap { $0.isEmpty ? nil : $0 } ?? (caption.isEmpty ? "(photos only)" : caption)
            let described = (note?.media ?? []).filter(\.described)
            let line = "- [\(entryHeader(entry))] \(text)\(described.isEmpty ? "" : " Media: " + described.map(\.text).joined(separator: " "))"
            if used + line.count > budget && !lines.isEmpty { break }
            lines.append(line); used += line.count
        }
        parts.append("Entries:\n" + lines.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    static func cleanSummary(_ reply: String) -> String { scalars(reply.trimmingCharacters(in: .whitespacesAndNewlines), textLimit) }

    /// "16–22 November 2026" for a week summary card.
    static func weekLabel(start: String, end: String) -> String {
        let a = Domain.formatDay(start, weekday: false), b = Domain.formatDay(end, weekday: false)
        let aParts = a.split(separator: " "), bParts = b.split(separator: " ")
        guard aParts.count == 3, bParts.count == 3 else { return "\(a) – \(b)" }
        if aParts[1] == bParts[1] && aParts[2] == bParts[2] { return "\(aParts[0])–\(b)" }
        if aParts[2] == bParts[2] { return "\(aParts[0]) \(aParts[1]) – \(b)" }
        return "\(a) – \(b)"
    }

    /// A video is sent only when its base64 (≈4 characters a token) fits in half the model's context.
    static func videoFits(bytes: Int, maxContext: Int?) -> Bool {
        guard let maxContext, maxContext > 0 else { return false }
        return Double((bytes + 2) / 3) <= Double(maxContext) / 2
    }

    // MARK: Runner

    /// Photos are scaled to at most 1024 px and sent as JPEG.
    private static func photoPayload(_ data: Data) -> (mime: String, data: Data)? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1024 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return ("image/jpeg", jpeg)
    }

    /// Describes the media one by one, then writes the note (summary + tags) for one entry.
    @discardableResult
    static func makeNote(store: Store, settings: Settings, model: ModelInfo, entry: Entry) async throws -> EntryNote {
        var media: [NoteMedia] = []
        for (index, item) in entry.media.enumerated() {
            let fits = model.vision && (item.type == "photo" ? item.bytes <= photoLimit : videoFits(bytes: item.bytes, maxContext: model.maxContext))
            guard fits, let data = try? Data(contentsOf: store.mediaURL(item)),
                  let payload = item.type == "photo" ? photoPayload(data) : (item.mime, data) else {
                let why = !model.vision ? "the model does not accept photos or video" : item.type == "video" ? "too large for the model’s context" : "the photo is too large"
                media.append(NoteMedia(id: item.id, text: "Not described: \(why).", described: false))
                continue
            }
            let reply = try await ModelClient.complete(settings, system: settings.mediaSystem, prompt: mediaPrompt(entry, item: item, index: index), media: [payload], model: model).reply
            media.append(NoteMedia(id: item.id, text: scalars(cleanSummary(reply), 600), described: true))
        }
        let reply = try await ModelClient.complete(settings, system: settings.noteSystem, prompt: notePrompt(entry, mediaNotes: media.filter(\.described)), model: model).reply
        let parsed = parseNoteReply(reply)
        return try store.put(EntryNote(entryId: entry.id, summary: parsed.summary.isEmpty ? scalars(cleanSummary(reply), 600) : parsed.summary, tags: parsed.tags,
                                       media: media, source: noteSource(entry), model: model.isOnDevice ? OnDeviceModel.title : model.id, createdAt: Clock.now()))
    }

    struct RunResult: Equatable { var done = 0, pending = 0; var reason: String? }

    @MainActor private static var running = false

    /// Makes what is due (notes, then daily, then weekly summaries), at most `limit` model jobs per run.
    /// `manual` runs even when automatic summaries are off (Settings › Summaries › Summarize now).
    @MainActor
    static func run(store: Store, settings: Settings, today: String = Domain.localDay(), limit: Int = 6, manual: Bool = false) async throws -> RunResult {
        guard !running else { return RunResult(reason: "Already summarizing.") }
        guard !settings.modelUrl.isEmpty || OnDeviceModel.isSelected(settings.modelId) || OnDeviceModel.isReady else {
            return RunResult(reason: "Connect a model (or turn on Apple Intelligence) to make summaries.")
        }
        guard settings.autoSummaries || manual else { return RunResult(reason: "Automatic summaries are off.") }
        running = true
        defer { running = false }
        let model = try await ModelClient.resolve(settings)
        var result = RunResult()
        for journal in try store.journals() {
            let entries = try store.entries(journal: journal.id).filter { !$0.archived }
            var notes = try store.notes(journal: journal.id)
            var summaries = Dictionary(try store.summaries(journal: journal.id).map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            for job in pendingWork(entries, notes: notes, summaries: summaries, today: today) {
                if case .drop(let key, let id) = job { try store.deleteSummary(id); summaries[key] = nil; continue }
                if result.done >= limit { result.pending += 1; continue }
                switch job {
                case .note(let entryId):
                    guard let entry = try store.entry(entryId) else { continue }
                    notes[entryId] = try await makeNote(store: store, settings: settings, model: model, entry: entry)
                case .day(let day):
                    let made = try await makeSummary(store: store, settings: settings, model: model, journalId: journal.id, kind: "day", start: day, end: day,
                                                     entries: entries, notes: notes, summaries: summaries)
                    summaries[made.key] = made
                case .week(let start, let end):
                    let made = try await makeSummary(store: store, settings: settings, model: model, journalId: journal.id, kind: "week", start: start, end: end,
                                                     entries: entries, notes: notes, summaries: summaries)
                    summaries[made.key] = made
                case .drop: break
                }
                result.done += 1
            }
        }
        return result
    }

    private static func makeSummary(store: Store, settings: Settings, model: ModelInfo, journalId: String, kind: String, start: String, end: String,
                                    entries: [Entry], notes: [String: EntryNote], summaries: [String: PeriodSummary]) async throws -> PeriodSummary {
        let items = entries.filter { kind == "day" ? $0.day == start : Domain.weekStart($0.day) == start }
        let days = kind == "week" ? summaries.values.filter { $0.period == "day" && $0.start >= start && $0.start <= end } : []
        let reply = try await ModelClient.complete(settings, system: kind == "day" ? settings.daySystem : settings.weekSystem,
                                                   prompt: periodPrompt(kind: kind, start: start, end: end, entries: items, notes: notes, daySummaries: days), model: model).reply
        let id = Store.summaryId(kind, journalId: journalId, start: start)
        return try store.put(PeriodSummary(id: id, journalId: journalId, period: kind, start: start, end: end, text: cleanSummary(reply), entryCount: items.count,
                                           source: periodSource(items), model: model.isOnDevice ? OnDeviceModel.title : model.id,
                                           hidden: (try store.summary(id))?.hidden ?? false, createdAt: Clock.now()))
    }
}
