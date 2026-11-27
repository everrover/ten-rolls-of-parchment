import Foundation

/// AI-drafted posts for sharing a short entry. Mirror of `src/share.js`.
enum SharePlatform: String, CaseIterable, Identifiable {
    case instagram, twitter
    var id: String { rawValue }
    var label: String { self == .instagram ? "Instagram" : "X (Twitter)" }
    var limit: Int { self == .instagram ? 2200 : 280 }
    func system(_ settings: Settings) -> String { self == .instagram ? settings.shareInstagramSystem : settings.shareTwitterSystem }
    func template(_ settings: Settings) -> String { self == .instagram ? settings.shareInstagramPrompt : settings.shareTwitterPrompt }
}

enum Share {
    /// Fills {{text}}, {{mood}}, {{tags}}, {{date}} and {{media}}. The note is always included, even without {{text}}.
    static func prompt(_ entry: Entry, platform: SharePlatform, settings: Settings) -> (system: String, prompt: String) {
        let values: [String: String] = [
            "text": Domain.plainText(entry.body),   // Markdown markers would otherwise end up in the post
            "mood": Mood(rawValue: entry.mood ?? 0)?.label.lowercased() ?? "not given",
            "tags": entry.tags.isEmpty ? "none" : entry.tags.map { "#\($0)" }.joined(separator: " "),
            "date": Domain.formatDay(entry.day, weekday: true, year: false),
            "media": Domain.mediaSummary(entry.media),
        ]
        let template = platform.template(settings)
        var prompt = template
        for (key, value) in values { prompt = prompt.replacingOccurrences(of: "{{\(key)}}", with: value) }
        if !template.contains("{{text}}") { prompt += "\n\nNote:\n\(values["text"]!)" }
        return (platform.system(settings), prompt)
    }

    /// Removes wrapping quotes/labels models like to add.
    static func clean(_ text: String) -> String {
        var draft = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^(?i)(caption|post|tweet)\\s*:\\s*", with: "", options: .regularExpression)
        if let first = draft.first, let last = draft.last, draft.count >= 2, "\"“'".contains(first), "\"”'".contains(last) {
            draft = String(draft.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return draft
    }

    /// Drafts a post with the chosen model (server or Apple on-device). Long entries are refused.
    static func draft(_ entry: Entry, platform: SharePlatform, settings: Settings) async throws -> (text: String, model: String) {
        guard entry.kind == .short else { throw AppError(409, "Long entries are private and can’t be shared.") }
        guard !entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AppError(400, "Write something first.") }
        let canUseDevice = OnDeviceModel.isSelected(settings.modelId) || (settings.modelUrl.isEmpty && OnDeviceModel.isReady)
        guard !settings.modelUrl.isEmpty || canUseDevice else {
            throw AppError(400, "Connect your local model (or turn on Apple Intelligence) in Settings to draft posts.")
        }
        let parts = prompt(entry, platform: platform, settings: settings)
        let result = try await ModelClient.complete(settings, system: parts.system, prompt: parts.prompt)
        return (clean(result.reply), result.modelUsed)
    }

    static func intentURL(_ text: String) -> URL? {
        var components = URLComponents(string: "https://twitter.com/intent/tweet")
        components?.queryItems = [URLQueryItem(name: "text", value: text)]
        return components?.url
    }
}
