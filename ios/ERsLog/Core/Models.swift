import Foundation

struct AppError: LocalizedError, Equatable {
    var status: Int
    var message: String
    init(_ status: Int, _ message: String) { self.status = status; self.message = message }
    var errorDescription: String? { message }
}

/// Same JSON shape as the web app (and the backup ZIP).
struct Journal: Codable, Identifiable, Hashable {
    var id: String
    var originalTitle: String
    var title: String
    var createdAt: String
    var updatedAt: String
}

/// A photo or video on a short entry. Files live in Application Support/media/<id>.<ext>.
struct MediaItem: Codable, Identifiable, Hashable {
    var id: String
    var type: String        // "photo" | "video"
    var ext: String         // jpg, png, webp, gif, mp4, mov
    var mime: String
    var bytes: Int
    var duration: Double?
    var position: Int
    var createdAt: String

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id); try container.encode(type, forKey: .type); try container.encode(ext, forKey: .ext)
        try container.encode(mime, forKey: .mime); try container.encode(bytes, forKey: .bytes); try container.encode(duration, forKey: .duration)
        try container.encode(position, forKey: .position); try container.encode(createdAt, forKey: .createdAt)
    }
}

/// Same JSON shape as the web app (and the backup ZIP). There are no titles; tags are the text's inline #hashtags.
struct Entry: Codable, Identifiable, Hashable {
    var id: String
    var journalId: String
    var day: String
    var body: String
    var mood: Int?
    var tags: [String]
    var starred: Bool
    var archived: Bool
    var prompt: String?
    // Geo-tag (schema 3): a place name, coordinates, hand-picked weather and a whole-degree °C temperature.
    var place: String?
    var latitude: Double?
    var longitude: Double?
    var weather: String?
    var temperature: Int?
    var media: [MediaItem] = []
    var createdAt: String
    var updatedAt: String

    /// Inferred from the length: under 320 characters is short (shareable, can carry media), otherwise long and private.
    var kind: EntryKind { Domain.kind(body) }

    enum CodingKeys: String, CodingKey { case id, journalId, day, body, mood, tags, starred, archived, prompt, place, latitude, longitude, weather, temperature, media, createdAt, updatedAt }
    // Encode nulls explicitly so the web importer sees the same fields it writes.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id); try container.encode(journalId, forKey: .journalId); try container.encode(day, forKey: .day)
        try container.encode(body, forKey: .body); try container.encode(mood, forKey: .mood)
        try container.encode(tags, forKey: .tags); try container.encode(starred, forKey: .starred); try container.encode(archived, forKey: .archived)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(place, forKey: .place); try container.encode(latitude, forKey: .latitude); try container.encode(longitude, forKey: .longitude)
        try container.encode(weather, forKey: .weather); try container.encode(temperature, forKey: .temperature)
        try container.encode(media, forKey: .media)
        try container.encode(createdAt, forKey: .createdAt); try container.encode(updatedAt, forKey: .updatedAt)
    }
}

/// Editable entry fields (what the editor saves).
struct EntryFields: Equatable {
    var day: String
    var body = ""
    var mood: Int?
    var prompt: String?
    var starred = false
    var place: String?
    var latitude: Double?
    var longitude: Double?
    var weather: String?
    var temperature: Int?

    init(day: String, prompt: String? = nil) { self.day = day; self.prompt = prompt }
    init(_ entry: Entry) {
        day = entry.day; body = entry.body; mood = entry.mood; prompt = entry.prompt; starred = entry.starred
        place = entry.place; latitude = entry.latitude; longitude = entry.longitude; weather = entry.weather; temperature = entry.temperature
    }
    var hasContent: Bool { !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || mood != nil }
}

/// Default prompt for "Ask AI" in the search bar; identical to DEFAULT_ASK_PROMPTS in src/defaults.js.
enum AskPrompts {
    static let system = "You are a thoughtful companion reading a person's private journal. Answer their question using only the journal entries provided. Mention the dates of the entries you rely on. If the entries do not answer the question, say so plainly. Be concise and kind; never invent events."
}

/// Default prompts for AI-drafted posts; identical to DEFAULT_SHARE_PROMPTS in src/defaults.js.
enum SharePrompts {
    static let instagramSystem = "You turn short notes from a person's private journal into Instagram captions. Keep their voice: first person, honest, warm. Never invent events, people, places or feelings that are not in the note. Reply with the caption only, without quotation marks or explanations."
    static let instagramPrompt = "Write an Instagram caption for this journal note.\n- 1 to 3 short lines, at most 2 emoji.\n- Then a blank line and 3 to 6 relevant hashtags. Prefer these if they fit: {{tags}}\n- The post shows {{media}}.\n\nNote from {{date}} (mood: {{mood}}):\n{{text}}"
    static let twitterSystem = "You turn short notes from a person's private journal into posts for X (Twitter). Keep their voice: first person and natural. Never invent details that are not in the note. Reply with the post text only, without quotation marks or explanations."
    static let twitterPrompt = "Rewrite this journal note as one post for X.\n- Hard limit: 280 characters including hashtags.\n- At most 2 hashtags, only if they fit naturally. Candidates: {{tags}}\n- No emoji unless the note uses them.\n\nNote from {{date}} (mood: {{mood}}):\n{{text}}"
}

/// Default instructions for AI notes and summaries; identical to DEFAULT_SUMMARY_PROMPTS in src/defaults.js.
enum SummaryPrompts {
    static let note = "You write private notes about one entry from a person's journal so it can be found and recalled later. Use only what the entry and the media descriptions say; never invent people, places or feelings. Reply in exactly this format:\nSummary: one or two plain sentences about what happened and how it felt.\nTags: 3 to 6 short lowercase topic words, separated by commas."
    static let media = "You describe one photo or video from a person's private journal so it can be recalled later. In one or two plain sentences say what it shows: the setting, objects, activity, light and mood. Do not guess names or identities of people. Reply with the description only."
    static let day = "You summarize one day of a person's private journal. Write two to four plain sentences in the second person (\"You…\") covering what happened, the mood, and any places or weather mentioned. Use only the material given; never invent events."
    static let week = "You write a short weekly summary of a person's private journal, shown to them in their own timeline. Write in the second person (\"You…\"), warm and plain, at most 90 words. Then add a line \"Highlights:\" followed by exactly three numbered items: the three most interesting moments of the week, each starting with its day. Use only the material given; never invent events."
}

/// AI notes for one entry (mirror of the web's notes table).
struct NoteMedia: Codable, Hashable { var id: String; var text: String; var described: Bool }
struct EntryNote: Codable, Hashable {
    var entryId: String
    var summary: String
    var tags: [String]
    var media: [NoteMedia]
    var source: String
    var model: String
    var createdAt: String
}
/// A daily or weekly summary; ids are `day:<journal>:<day>` / `week:<journal>:<monday>` on both platforms.
struct PeriodSummary: Codable, Hashable, Identifiable {
    var id: String
    var journalId: String
    var period: String      // "day" | "week"
    var start: String
    var end: String
    var text: String
    var entryCount: Int
    var source: String
    var model: String
    var hidden: Bool
    var createdAt: String
    var key: String { "\(period):\(start)" }
}

struct Settings: Codable, Equatable {
    // Local AI connection: used by Ask AI (search bar) and by share drafts, only when you ask.
    var modelUrl = ""
    var modelToken = ""
    var modelId = ""
    // Writing
    var dailyGoal = 250
    // Summaries (run in the background while this is on and a model is available) and Ask AI's context size (0 = automatic)
    var autoSummaries = true
    var askBudget = 0
    // AI prompts
    var askSystem = AskPrompts.system
    var shareInstagramSystem = SharePrompts.instagramSystem
    var shareInstagramPrompt = SharePrompts.instagramPrompt
    var shareTwitterSystem = SharePrompts.twitterSystem
    var shareTwitterPrompt = SharePrompts.twitterPrompt
    var noteSystem = SummaryPrompts.note
    var mediaSystem = SummaryPrompts.media
    var daySystem = SummaryPrompts.day
    var weekSystem = SummaryPrompts.week

    /// Ask AI context sizes in characters (same as ASK_BUDGETS in src/defaults.js).
    static let askBudgets = [0, 2500, 4000, 8000, 16000, 32000]
    static let shareKeys = ["shareInstagramSystem", "shareInstagramPrompt", "shareTwitterSystem", "shareTwitterPrompt"]
    static let summaryKeys = ["noteSystem", "mediaSystem", "daySystem", "weekSystem"]
    static let promptKeys = ["askSystem"] + shareKeys + summaryKeys
    /// The daily word goal is one of these (same as GOAL_OPTIONS in src/defaults.js).
    static let goalOptions = [250, 320, 640, 1000]

    init() {}
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Settings()
        modelUrl = try container.decodeIfPresent(String.self, forKey: .modelUrl) ?? defaults.modelUrl
        modelToken = try container.decodeIfPresent(String.self, forKey: .modelToken) ?? defaults.modelToken
        modelId = try container.decodeIfPresent(String.self, forKey: .modelId) ?? defaults.modelId
        let goal = try container.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? defaults.dailyGoal
        dailyGoal = Settings.goalOptions.contains(goal) ? goal : defaults.dailyGoal
        askSystem = try container.decodeIfPresent(String.self, forKey: .askSystem) ?? defaults.askSystem
        shareInstagramSystem = try container.decodeIfPresent(String.self, forKey: .shareInstagramSystem) ?? defaults.shareInstagramSystem
        shareInstagramPrompt = try container.decodeIfPresent(String.self, forKey: .shareInstagramPrompt) ?? defaults.shareInstagramPrompt
        shareTwitterSystem = try container.decodeIfPresent(String.self, forKey: .shareTwitterSystem) ?? defaults.shareTwitterSystem
        shareTwitterPrompt = try container.decodeIfPresent(String.self, forKey: .shareTwitterPrompt) ?? defaults.shareTwitterPrompt
        autoSummaries = (try? container.decodeIfPresent(Bool.self, forKey: .autoSummaries)) ?? defaults.autoSummaries
        let budget = (try? container.decodeIfPresent(Int.self, forKey: .askBudget)) ?? defaults.askBudget
        askBudget = Settings.askBudgets.contains(budget) ? budget : defaults.askBudget
        noteSystem = try container.decodeIfPresent(String.self, forKey: .noteSystem) ?? defaults.noteSystem
        mediaSystem = try container.decodeIfPresent(String.self, forKey: .mediaSystem) ?? defaults.mediaSystem
        daySystem = try container.decodeIfPresent(String.self, forKey: .daySystem) ?? defaults.daySystem
        weekSystem = try container.decodeIfPresent(String.self, forKey: .weekSystem) ?? defaults.weekSystem
    }
}

enum Limits {
    static let body = 200_000, prompt = 500, journalTitle = 80, place = 120
}

enum Clock {
    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    /// Same shape as JavaScript's toISOString(), so timestamps compare as strings on both platforms.
    static func now() -> String { iso.string(from: Date()) }
    static func normalized(_ value: String) -> String? {
        if let date = iso.date(from: value) { return iso.string(from: date) }
        let plain = ISO8601DateFormatter()
        return plain.date(from: value).map { iso.string(from: $0) }
    }
}
