import Foundation
import CryptoKit

/// Mirror of `lib/domain.js`. Both sides pin the same values in their tests (test/domain.test.js, DomainTests.swift).
enum Domain {
    // MARK: Text

    /// Unicode NFKC, trimmed, single spaces, English lower case.
    static func normalize(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased(with: Locale(identifier: "en"))
    }

    static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(normalize(value).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static func journalId(_ originalTitle: String) -> String { sha256(originalTitle) }

    private static let wordPattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:['’-][\\p{L}\\p{N}]+)*")
    static func wordCount(_ text: String) -> Int {
        wordPattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
    static func words(_ entry: Entry) -> Int { wordCount(entry.body) }
    static func readingMinutes(_ words: Int) -> Int { max(1, Int((Double(words) / 200).rounded())) }

    /// 32-bit FNV-1a over UTF-8, identical to the JavaScript version.
    static func fnv1a(_ text: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for byte in text.utf8 { hash ^= UInt32(byte); hash = hash &* 0x0100_0193 }
        return hash
    }
    /// FNV-1a as 8 hex digits: a fingerprint that tells when an AI note or summary is out of date (fnvHex in JS).
    static func fnvHex(_ text: String) -> String { String(format: "%08x", fnv1a(text)) }

    static let prompts: [String] = {
        guard let url = Bundle.main.url(forResource: "prompts", withExtension: "json"),
              let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([String].self, from: data), !list.isEmpty
        else { return ["What is on your mind today?"] }
        return list
    }()
    static func dailyPrompt(_ day: String, shift: Int = 0, prompts: [String] = Domain.prompts) -> String {
        prompts[Int((UInt64(fnv1a("prompt:\(day)")) + UInt64(shift)) % UInt64(prompts.count))]
    }

    // MARK: Entry kinds

    /// Short entries (the default) stay under 320 characters, can carry media and can be shared. Long entries are private.
    static let shortLimit = 320
    static let maxPhotos = 3
    static let maxVideoSeconds = 120.0
    /// Characters as Unicode code points (JavaScript: [...text].length), so both apps agree.
    static func charCount(_ text: String) -> Int { text.unicodeScalars.count }
    static func fitsShort(_ body: String) -> Bool { charCount(body) < shortLimit }
    static func kind(_ body: String) -> EntryKind { fitsShort(body) ? .short : .long }
    static func mediaSummary(_ media: [MediaItem]) -> String {
        if let video = media.first(where: { $0.type == "video" }) { return "a \(Int((video.duration ?? 0).rounded()))-second video" }
        let photos = media.filter { $0.type == "photo" }.count
        return photos == 0 ? "no photos or video" : "\(photos) photo\(photos == 1 ? "" : "s")"
    }

    // MARK: Tags (written inline as #hashtags)

    /// Same pattern as HASHTAG in lib/domain.js: "#" not after a word character, "/", "&" or "#".
    static let hashtag = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_&/#])#([\\p{L}\\p{N}_][\\p{L}\\p{N}_-]*)")
    static func hashtagRanges(_ text: String) -> [NSRange] { hashtag.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) }
    /// Tags are the inline #hashtags of the text, normalized, in first-occurrence order, at most 12.
    static func extractTags(_ text: String) -> [String] {
        let ns = text as NSString
        return parseTags(hashtag.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1)).replacingOccurrences(of: "-+$", with: "", options: .regularExpression)
        })
    }
    /// Schema 1 → 2: folds an old entry's title and any tags not already written inline into its text.
    static func mergeLegacyText(title: String, body: String, tags: [String]) -> String {
        var text = body
        let heading = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !heading.isEmpty { text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? heading : "\(heading)\n\n\(text)" }
        let present = extractTags(text)
        let missing = parseTags(tags).map { $0.replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression) }.filter { !present.contains($0) }
        if !missing.isEmpty {
            let trimmed = text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            text = trimmed + (trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n") + missing.map { "#\($0)" }.joined(separator: " ")
        }
        return text
    }

    static let maxTags = 12
    static func parseTags(_ value: String) -> [String] { parseTags(value.components(separatedBy: CharacterSet(charactersIn: ",\n"))) }
    static func parseTags(_ parts: [String]) -> [String] {
        var tags: [String] = []
        for part in parts {
            var tag = part
            while tag.hasPrefix("#") { tag.removeFirst() }
            tag = String(normalize(tag).prefix(40))
            if !tag.isEmpty, !tags.contains(tag) { tags.append(tag) }
            if tags.count == maxTags { break }
        }
        return tags
    }

    // MARK: Days (YYYY-MM-DD local calendar dates)

    private static let utc: Calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!; return calendar }()
    private static let dayFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = utc; formatter.timeZone = utc.timeZone; formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    static func date(_ day: String) -> Date? {
        guard day.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil, let date = dayFormat.date(from: day),
              dayFormat.string(from: date) == day else { return nil }
        return date
    }
    static func validDay(_ day: String) -> Bool { date(day) != nil }
    static func localDay(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    /// The local-calendar Date for a day string (for DatePicker).
    static func localDate(_ day: String, calendar: Calendar = .current) -> Date {
        guard let utcDate = date(day) else { return Date() }
        let parts = utc.dateComponents([.year, .month, .day], from: utcDate)
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? Date()
    }
    static func addDays(_ day: String, _ amount: Int) -> String {
        guard let date = date(day), let moved = utc.date(byAdding: .day, value: amount, to: date) else { return day }
        return dayFormat.string(from: moved)
    }
    /// 0 = Sunday, like JavaScript's getUTCDay.
    static func weekday(_ day: String) -> Int { date(day).map { utc.component(.weekday, from: $0) - 1 } ?? 0 }
    /// The Monday that starts the week containing `day`.
    static func weekStart(_ day: String) -> String { addDays(day, -((weekday(day) + 6) % 7)) }
    static func formatDay(_ day: String, weekday: Bool = true, year: Bool = true) -> String {
        guard let date = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB"); formatter.timeZone = utc.timeZone
        formatter.dateFormat = (weekday ? "EEEE " : "") + "d MMMM" + (year ? " yyyy" : "")
        return formatter.string(from: date)
    }
    static func dayOfMonth(_ day: String) -> String { date(day).map { String(utc.component(.day, from: $0)) } ?? "" }
    static func monthKey(_ day: String) -> String { String(day.prefix(7)) }
    static func formatMonth(_ key: String) -> String {
        guard let date = date("\(key)-01") else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB"); formatter.timeZone = utc.timeZone; formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
    static func onThisDay(_ day: String, today: String) -> Bool { day.dropFirst(5) == today.dropFirst(5) && day < today }

    // MARK: Ordering, search, excerpts

    /// Newest day first; within a day, newest created first.
    static func ordered(_ a: Entry, _ b: Entry) -> Bool {
        if a.day != b.day { return a.day > b.day }
        if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
        return a.id < b.id
    }

    static func plainText(_ markdown: String) -> String {
        var text = markdown
        let rules: [(String, String)] = [
            ("```[\\s\\S]*?```", " "), ("!\\[[^\\]]*\\]\\([^)]*\\)", " "), ("\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),
            ("(?m)^\\s{0,3}(#{1,6}|>|[-*+]|\\d+\\.)\\s+", ""), ("[*_`~]+", ""), ("\\s+", " "),
        ]
        for (pattern, template) in rules { text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression) }
        return text.trimmingCharacters(in: .whitespaces)
    }
    static func excerpt(_ markdown: String, limit: Int = 220) -> String {
        let text = plainText(markdown)
        guard text.count > limit else { return text }
        let cut = String(text.prefix(limit))
        let lastSpace = cut.lastIndex(of: " ").map { cut.distance(from: cut.startIndex, to: $0) } ?? -1
        return String(cut.prefix(max(lastSpace, limit - 30))).trimmingCharacters(in: .whitespaces) + "…"
    }
    /// Search over the text, tags and prompt. "#tag" terms must match a tag exactly.
    static func matches(_ entry: Entry, query: String) -> Bool {
        let terms = normalize(query).split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return true }
        let haystack = normalize(([plainText(entry.body), entry.prompt ?? "", entry.place ?? ""] + entry.tags).joined(separator: " "))
        return terms.allSatisfy { term in
            term.hasPrefix("#") && term.count > 1 ? entry.tags.contains(String(term.dropFirst())) : haystack.contains(term)
        }
    }

    // MARK: Writing history

    static func level(words: Int, goal: Int) -> WritingLevel {
        guard words > 0 else { return .none }
        guard goal > 0 else { return .all }
        let ratio = Double(words) / Double(goal)
        return ratio >= 1 ? .all : ratio >= 0.5 ? .partial : .some
    }
    static func wordsByDay(_ entries: [Entry]) -> [String: Int] {
        var days: [String: Int] = [:]
        for entry in entries where !entry.archived {
            let words = Domain.words(entry)
            if words > 0 { days[entry.day, default: 0] += words }
        }
        return days
    }
    /// Consecutive days with writing, ending today (or yesterday, so the streak survives until today ends).
    static func currentStreak(_ days: [String: Int], today: String) -> Int {
        var day = days[today] != nil ? today : addDays(today, -1), count = 0
        while days[day] != nil { count += 1; day = addDays(day, -1) }
        return count
    }
    static func longestStreak(_ days: [String: Int]) -> Int {
        var best = 0, run = 0, previous: String?
        for day in days.keys.sorted() {
            run = previous.map { addDays($0, 1) == day } == true ? run + 1 : 1
            best = max(best, run); previous = day
        }
        return best
    }
    static func stats(_ entries: [Entry], today: String, goal: Int) -> JournalStats {
        let days = wordsByDay(entries)
        return JournalStats(entries: entries.filter { !$0.archived }.count, words: days.values.reduce(0, +), streak: currentStreak(days, today: today),
                            longest: longestStreak(days), todayWords: days[today] ?? 0, days: days)
    }
    /// Week columns (Monday first) covering the last `weeks` weeks up to `today`; nil marks future days.
    static func heatmapWeeks(today: String, weeks: Int = 53) -> [[String?]] {
        let offset = (weekday(today) + 6) % 7
        let start = addDays(today, -offset - (weeks - 1) * 7)
        return (0..<weeks).map { week in (0..<7).map { index in
            let day = addDays(start, week * 7 + index)
            return day > today ? nil : day
        } }
    }

    // MARK: Feed captions

    /// Caption text for a post: Markdown markers removed, line breaks kept, cut near `limit` code points at a word boundary.
    static func caption(_ body: String, limit: Int = shortLimit) -> (text: String, more: Bool) {
        var text = body
        let rules: [(String, String)] = [
            ("```[\\s\\S]*?```", " "), ("!\\[[^\\]]*\\]\\([^)]*\\)", " "), ("\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),
            ("(?m)^[ \\t]{0,3}(#{1,6}|>|[-*+]|\\d+\\.)[ \\t]+", ""), ("[*`~]+", ""), ("[ \\t]+", " "), (" ?\\n ?", "\n"), ("\\n{3,}", "\n\n"),
        ]
        for (pattern, template) in rules { text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let scalars = Array(text.unicodeScalars)
        guard scalars.count > limit else { return (text, false) }
        var cut = Array(scalars.prefix(limit))
        if let space = cut.lastIndex(where: { $0 == " " || $0 == "\n" }), space > 0, space > cut.count - 40 { cut = Array(cut.prefix(space)) }
        var view = String.UnicodeScalarView(); view.append(contentsOf: cut)
        return (String(view).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression), true)
    }

    // MARK: Stats ranges

    /// The last `count` days ending today, oldest first.
    static func lastDays(_ today: String, count: Int = 7) -> [String] { (0..<count).map { addDays(today, $0 - count + 1) } }
    /// Monday-first weeks for the month containing `day`; days outside the month are nil.
    static func monthWeeks(_ day: String) -> [[String?]] {
        let month = String(day.prefix(7)), first = "\(month)-01"
        var cursor = addDays(first, -((weekday(first) + 6) % 7)), weeks: [[String?]] = []
        repeat {
            weeks.append((0..<7).map { let value = addDays(cursor, $0); return value.hasPrefix(month) ? value : nil })
            cursor = addDays(cursor, 7)
        } while String(cursor.prefix(7)) <= month
        return weeks
    }
    /// First day of the month `amount` months away.
    static func addMonths(_ day: String, _ amount: Int) -> String {
        guard let date = date("\(day.prefix(7))-01"), let moved = utc.date(byAdding: .month, value: amount, to: date) else { return day }
        return dayFormat.string(from: moved)
    }
    static func weekdayShort(_ day: String) -> String {
        guard let date = date(day) else { return "" }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_GB"); formatter.timeZone = utc.timeZone; formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    // MARK: Markdown export

    static func markdown(_ entry: Entry, journalTitle: String = "") -> String {
        let meta = [formatDay(entry.day), journalTitle, Mood(rawValue: entry.mood ?? 0).map { "Mood: \($0.label)" } ?? "", placeLine(entry)].filter { !$0.isEmpty }.joined(separator: " · ")
        let prompt = entry.prompt.map { "> \($0)\n\n" } ?? ""
        return "# \(formatDay(entry.day))\n\n_\(meta)_\n\n\(prompt)\(entry.body.trimmingCharacters(in: .whitespacesAndNewlines))\n"
    }
    /// File name from the date and the first few words of the text (same as entryFileName in lib/domain.js).
    static func fileName(_ entry: Entry) -> String {
        let words = normalize(plainText(entry.body).replacingOccurrences(of: "#", with: "")).split(separator: " ").prefix(6).joined(separator: " ")
        var slug = words.replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: "-", options: .regularExpression)
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "\(entry.day)-\(slug.isEmpty ? "entry" : String(slug.prefix(60))).md"
    }
}

enum WritingLevel: String { case none, some, partial, all }

enum EntryKind: String, Codable { case short, long }

/// First non-empty line, for lists (entries have no titles).
func firstLine(_ body: String) -> String {
    body.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "^[#>*\\-\\s]+", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        .first { !$0.isEmpty }.map { String($0.prefix(60)) } ?? "Untitled entry"
}

struct JournalStats: Equatable {
    var entries = 0, words = 0, streak = 0, longest = 0, todayWords = 0
    var days: [String: Int] = [:]
}

/// Weather chosen by hand (same ids as WEATHER in lib/domain.js).
enum Weather: String, CaseIterable, Identifiable {
    case sunny, partlyCloudy = "partly-cloudy", cloudy, rainy, stormy, snowy, foggy, windy
    var id: String { rawValue }
    var label: String { ["Sunny", "Partly cloudy", "Cloudy", "Rainy", "Stormy", "Snowy", "Foggy", "Windy"][Weather.allCases.firstIndex(of: self)!] }
    var glyph: String { ["☀️", "⛅", "☁️", "🌧️", "⛈️", "❄️", "🌫️", "💨"][Weather.allCases.firstIndex(of: self)!] }
    var symbol: String { ["sun.max", "cloud.sun", "cloud", "cloud.rain", "cloud.bolt.rain", "snowflake", "cloud.fog", "wind"][Weather.allCases.firstIndex(of: self)!] }
    static let temperatureRange = -90...60
}

extension Domain {
    /// "Lisbon · 🌧️ Rainy 14°" (coordinates when there is no place name); empty when nothing is set.
    static func placeLine(_ entry: Entry) -> String {
        let weather = entry.weather.flatMap(Weather.init(rawValue:))
        var place = entry.place ?? ""
        if place.isEmpty, let latitude = entry.latitude, let longitude = entry.longitude { place = String(format: "%.3f, %.3f", latitude, longitude) }
        let sky = [weather.map { "\($0.glyph) \($0.label)" } ?? "", entry.temperature.map { "\($0)°" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        return [place, sky].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

enum Mood: Int, CaseIterable, Identifiable {
    case rough = 1, low, okay, good, great
    var id: Int { rawValue }
    var label: String { ["Rough", "Low", "Okay", "Good", "Great"][rawValue - 1] }
    var glyph: String { ["😣", "😕", "😐", "🙂", "😄"][rawValue - 1] }
}
