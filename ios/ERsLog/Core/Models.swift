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
    var media: [MediaItem] = []
    var createdAt: String
    var updatedAt: String

    /// Inferred from the length: under 320 characters is short (shareable, can carry media), otherwise long and private.
    var kind: EntryKind { Domain.kind(body) }

    enum CodingKeys: String, CodingKey { case id, journalId, day, body, mood, tags, starred, archived, prompt, media, createdAt, updatedAt }
    // Encode nulls explicitly so the web importer sees the same fields it writes.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id); try container.encode(journalId, forKey: .journalId); try container.encode(day, forKey: .day)
        try container.encode(body, forKey: .body); try container.encode(mood, forKey: .mood)
        try container.encode(tags, forKey: .tags); try container.encode(starred, forKey: .starred); try container.encode(archived, forKey: .archived)
        try container.encode(prompt, forKey: .prompt); try container.encode(media, forKey: .media)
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

    init(day: String, prompt: String? = nil) { self.day = day; self.prompt = prompt }
    init(_ entry: Entry) { day = entry.day; body = entry.body; mood = entry.mood; prompt = entry.prompt; starred = entry.starred }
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

struct Settings: Codable, Equatable {
    // Local AI connection: used by Ask AI (search bar) and by share drafts, only when you ask.
    var modelUrl = ""
    var modelToken = ""
    var modelId = ""
    // Writing
    var dailyGoal = 250
    // AI prompts
    var askSystem = AskPrompts.system
    var shareInstagramSystem = SharePrompts.instagramSystem
    var shareInstagramPrompt = SharePrompts.instagramPrompt
    var shareTwitterSystem = SharePrompts.twitterSystem
    var shareTwitterPrompt = SharePrompts.twitterPrompt

    static let shareKeys = ["shareInstagramSystem", "shareInstagramPrompt", "shareTwitterSystem", "shareTwitterPrompt"]
    static let promptKeys = ["askSystem"] + shareKeys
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
    }
}

enum Limits {
    static let body = 200_000, prompt = 500, journalTitle = 80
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
