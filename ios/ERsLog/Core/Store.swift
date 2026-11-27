import Foundation

/// Port of `src/store.js`: the same SQLite schema (version 3), identities and rules.
final class Store {
    static let schemaVersion = 3
    private static let entryColumns: [(String, String)] = [("place", "TEXT"), ("latitude", "REAL"), ("longitude", "REAL"), ("weather", "TEXT"), ("temperature", "INTEGER")]
    static func summaryId(_ period: String, journalId: String, start: String) -> String { "\(period):\(journalId):\(start)" }
    static let defaultJournal = "My Journal"
    let db: Database
    let path: String
    let mediaDir: URL

    static var defaultPath: String {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Included in device backups; protected at rest by iOS Data Protection (see init).
        let path = folder.appendingPathComponent("erslog.sqlite").path
        // Before the rename the database was parchment.sqlite: move it (and its WAL files) over once.
        let legacy = folder.appendingPathComponent("parchment.sqlite").path, files = FileManager.default
        if !files.fileExists(atPath: path) && files.fileExists(atPath: legacy) {
            for suffix in ["", "-wal", "-shm"] where files.fileExists(atPath: legacy + suffix) { try? files.moveItem(atPath: legacy + suffix, toPath: path + suffix) }
        }
        return path
    }

    /// `":memory:"` keeps media in a temporary folder.
    init(path: String = Store.defaultPath) throws {
        self.path = path
        mediaDir = path == ":memory:"
            ? FileManager.default.temporaryDirectory.appendingPathComponent("erslog-media-\(UUID().uuidString)")
            : URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("media")
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        db = try Database(path: path)
        try db.exec("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")
        if path != ":memory:" {
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: path)
        }
        try migrate()
    }

    private func migrate() throws {
        try db.exec("""
            CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS journals (
              id TEXT PRIMARY KEY, original_title TEXT NOT NULL, title TEXT NOT NULL,
              created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS entries (
              id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id),
              day TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',
              mood INTEGER, tags TEXT NOT NULL DEFAULT '[]', starred INTEGER NOT NULL DEFAULT 0,
              archived INTEGER NOT NULL DEFAULT 0, prompt TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
              place TEXT, latitude REAL, longitude REAL, weather TEXT, temperature INTEGER);
            CREATE INDEX IF NOT EXISTS entries_journal_day ON entries (journal_id, day);
            CREATE TABLE IF NOT EXISTS media (
              id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
              type TEXT NOT NULL, ext TEXT NOT NULL, mime TEXT NOT NULL, bytes INTEGER NOT NULL, duration REAL,
              position INTEGER NOT NULL, created_at TEXT NOT NULL);
            CREATE INDEX IF NOT EXISTS media_entry ON media (entry_id, position);
            CREATE TABLE IF NOT EXISTS notes (
              entry_id TEXT PRIMARY KEY REFERENCES entries(id) ON DELETE CASCADE, summary TEXT NOT NULL, tags TEXT NOT NULL DEFAULT '[]',
              media TEXT NOT NULL DEFAULT '[]', source TEXT NOT NULL, model TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS summaries (
              id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id), period TEXT NOT NULL, start_day TEXT NOT NULL, end_day TEXT NOT NULL,
              text TEXT NOT NULL, entry_count INTEGER NOT NULL DEFAULT 0, source TEXT NOT NULL, model TEXT NOT NULL DEFAULT '',
              hidden INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
            CREATE INDEX IF NOT EXISTS summaries_journal ON summaries (journal_id, period, start_day);
            """)
        let version = Int(meta("schemaVersion") ?? "0") ?? 0
        if version > Store.schemaVersion { throw AppError(500, "This database was written by a newer version (schema \(version)).") }
        if version == 1 { try migrateFromV1() }
        // Schema 3 added place and weather to entries (notes and summaries are new tables, created above).
        let columns = try db.rows("PRAGMA table_info(entries)").compactMap { $0["name"]?.string }
        for (name, type) in Store.entryColumns where !columns.contains(name) { try db.exec("ALTER TABLE entries ADD COLUMN \(name) \(type)") }
        if version < Store.schemaVersion { try setMeta("schemaVersion", "\(Store.schemaVersion)") }
        if try journals().isEmpty { _ = try createJournal(Store.defaultJournal) }
    }

    /// Schema 1 had titles and a separate tag list: fold both into the text, then drop the title column. A copy is kept first.
    private func migrateFromV1() throws {
        if path != ":memory:" {
            let backup = path + ".before-v2.sqlite"
            if !FileManager.default.fileExists(atPath: backup) { try db.exec("VACUUM INTO '\(backup.replacingOccurrences(of: "'", with: "''"))'") }
        }
        try transaction {
            let columns = try db.rows("PRAGMA table_info(entries)").compactMap { $0["name"]?.string }
            guard columns.contains("title") else { return }
            for row in try db.rows("SELECT id, title, body, tags FROM entries") {
                let tags = (try? JSONDecoder().decode([String].self, from: Data((row["tags"]?.string ?? "[]").utf8))) ?? []
                let body = Domain.mergeLegacyText(title: row["title"]?.string ?? "", body: row["body"]?.string ?? "", tags: tags)
                try db.run("UPDATE entries SET body = ?, tags = ? WHERE id = ?", [.text(body), .text(tagsJSON(Domain.extractTags(body))), .text(row["id"]?.string ?? "")])
            }
            try db.exec("ALTER TABLE entries DROP COLUMN title")
        }
    }

    // MARK: Meta (values are JSON text, as on the web)

    func meta(_ key: String) -> String? { (try? db.row("SELECT value FROM meta WHERE key = ?", [.text(key)]))??["value"]?.string }
    func setMeta(_ key: String, _ json: String) throws {
        try db.run("INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(key), .text(json)])
    }
    private func jsonString(_ value: String) -> String {
        String(data: (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)) ?? Data("\"\"".utf8), encoding: .utf8) ?? "\"\""
    }
    private func decodeString(_ json: String?) -> String? {
        json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) as? String }
    }

    func transaction<T>(_ work: () throws -> T) throws -> T {
        try db.exec("BEGIN IMMEDIATE")
        do { let result = try work(); try db.exec("COMMIT"); return result } catch { try? db.exec("ROLLBACK"); throw error }
    }

    // MARK: Settings

    func settings() -> Settings {
        guard let json = meta("settings"), let settings = try? JSONDecoder().decode(Settings.self, from: Data(json.utf8)) else { return Settings() }
        return settings
    }
    func save(_ settings: Settings) throws {
        try setMeta("settings", String(data: try JSONEncoder().encode(settings), encoding: .utf8)!)
    }

    // MARK: Journals

    private func journal(from row: [String: SQLValue]) -> Journal {
        Journal(id: row["id"]?.string ?? "", originalTitle: row["original_title"]?.string ?? "", title: row["title"]?.string ?? "",
                createdAt: row["created_at"]?.string ?? "", updatedAt: row["updated_at"]?.string ?? "")
    }
    func journals() throws -> [Journal] { try db.rows("SELECT * FROM journals ORDER BY created_at, id").map(journal(from:)) }
    func journal(_ id: String) throws -> Journal? { try db.row("SELECT * FROM journals WHERE id = ?", [.text(id)]).map(journal(from:)) }

    static func cleanTitle(_ title: String) throws -> String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        guard !clean.isEmpty, clean.count <= Limits.journalTitle else { throw AppError(400, "Journal name must be 1–\(Limits.journalTitle) characters.") }
        return clean
    }
    func createJournal(_ title: String) throws -> Journal {
        let clean = try Store.cleanTitle(title)
        let id = Domain.journalId(clean)
        if try journal(id) != nil { throw AppError(409, "A journal with that name already exists.") }
        let time = Clock.now()
        try db.run("INSERT INTO journals (id, original_title, title, created_at, updated_at) VALUES (?, ?, ?, ?, ?)", [.text(id), .text(clean), .text(clean), .text(time), .text(time)])
        if meta("selectedJournalId") == nil { try setMeta("selectedJournalId", jsonString(id)) }
        return try journal(id)!
    }
    func renameJournal(_ id: String, title: String) throws -> Journal {
        guard let current = try journal(id) else { throw AppError(404, "Journal not found.") }
        let clean = try Store.cleanTitle(title)
        if clean != current.title { try db.run("UPDATE journals SET title = ?, updated_at = ? WHERE id = ?", [.text(clean), .text(Clock.now()), .text(id)]) }
        return try journal(id)!
    }
    func selectedJournalId() throws -> String {
        if let id = decodeString(meta("selectedJournalId")), try journal(id) != nil { return id }
        return try journals()[0].id
    }
    func selectJournal(_ id: String) throws {
        guard try journal(id) != nil else { throw AppError(404, "Journal not found.") }
        try setMeta("selectedJournalId", jsonString(id))
    }

    // MARK: Entries

    private func media(from row: [String: SQLValue]) -> MediaItem {
        var duration: Double?
        if case .real(let value) = row["duration"] { duration = value } else if case .int(let value) = row["duration"] { duration = Double(value) }
        return MediaItem(id: row["id"]?.string ?? "", type: row["type"]?.string ?? "", ext: row["ext"]?.string ?? "", mime: row["mime"]?.string ?? "",
                         bytes: Int(row["bytes"]?.int ?? 0), duration: duration, position: Int(row["position"]?.int ?? 0), createdAt: row["created_at"]?.string ?? "")
    }
    private func double(_ value: SQLValue?) -> Double? {
        if case .real(let number) = value { return number }
        if case .int(let number) = value { return Double(number) }
        return nil
    }
    private func entry(from row: [String: SQLValue]) throws -> Entry {
        let id = row["id"]?.string ?? ""
        let tags = (try? JSONDecoder().decode([String].self, from: Data((row["tags"]?.string ?? "[]").utf8))) ?? []
        let media = try db.rows("SELECT * FROM media WHERE entry_id = ? ORDER BY position, created_at", [.text(id)]).map(media(from:))
        return Entry(id: id, journalId: row["journal_id"]?.string ?? "", day: row["day"]?.string ?? "",
                     body: row["body"]?.string ?? "", mood: row["mood"]?.int.map(Int.init),
                     tags: tags, starred: row["starred"]?.int == 1, archived: row["archived"]?.int == 1, prompt: row["prompt"]?.string,
                     place: row["place"]?.string, latitude: double(row["latitude"]), longitude: double(row["longitude"]), weather: row["weather"]?.string,
                     temperature: row["temperature"]?.int.map(Int.init), media: media,
                     createdAt: row["created_at"]?.string ?? "", updatedAt: row["updated_at"]?.string ?? "")
    }
    func entry(_ id: String) throws -> Entry? { try db.row("SELECT * FROM entries WHERE id = ?", [.text(id)]).map(entry(from:)) }
    func entries(journal id: String) throws -> [Entry] { try db.rows("SELECT * FROM entries WHERE journal_id = ?", [.text(id)]).map(entry(from:)).sorted(by: Domain.ordered) }
    func archived() throws -> [Entry] { try db.rows("SELECT * FROM entries WHERE archived = 1").map(entry(from:)).sorted(by: Domain.ordered) }
    func allEntries() throws -> [Entry] { try db.rows("SELECT * FROM entries").map(entry(from:)).sorted(by: Domain.ordered) }

    static func validate(_ fields: EntryFields) throws -> EntryFields {
        guard Domain.validDay(fields.day) else { throw AppError(400, "day must be a YYYY-MM-DD date.") }
        guard fields.body.utf16.count <= Limits.body else { throw AppError(400, "The entry is too long.") }
        if let mood = fields.mood, !(1...5).contains(mood) { throw AppError(400, "mood must be 1–5 or empty.") }
        if let prompt = fields.prompt, prompt.count > Limits.prompt { throw AppError(400, "prompt is too long.") }
        var clean = fields
        clean.prompt = fields.prompt?.isEmpty == true ? nil : fields.prompt
        let place = fields.place?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        guard (place ?? "").count <= Limits.place else { throw AppError(400, "The place can be at most \(Limits.place) characters.") }
        clean.place = place?.isEmpty == true ? nil : place
        guard (fields.latitude == nil) == (fields.longitude == nil) else { throw AppError(400, "Send both latitude and longitude, or neither.") }
        if let latitude = fields.latitude, let longitude = fields.longitude, !(latitude.isFinite && abs(latitude) <= 90 && longitude.isFinite && abs(longitude) <= 180) {
            throw AppError(400, "Invalid coordinates.")
        }
        if let weather = fields.weather, Weather(rawValue: weather) == nil { throw AppError(400, "Unknown weather.") }
        if let temperature = fields.temperature, !Weather.temperatureRange.contains(temperature) { throw AppError(400, "Temperature must be a whole number of °C.") }
        return clean
    }

    func createEntry(journal id: String, _ input: EntryFields) throws -> Entry {
        guard try journal(id) != nil else { throw AppError(404, "Journal not found.") }
        let fields = try Store.validate(input)
        let entryId = UUID().uuidString.lowercased(), time = Clock.now()
        try db.run("""
            INSERT INTO entries (id, journal_id, day, body, mood, tags, starred, archived, prompt, place, latitude, longitude, weather, temperature, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [.text(entryId), .text(id), .text(fields.day), .text(fields.body), fields.mood.map { .int(Int64($0)) } ?? .null,
                  .text(tagsJSON(Domain.extractTags(fields.body))), .int(fields.starred ? 1 : 0), fields.prompt.map { .text($0) } ?? .null]
                  + Store.whereValues(place: fields.place, latitude: fields.latitude, longitude: fields.longitude, weather: fields.weather, temperature: fields.temperature)
                  + [.text(time), .text(time)])
        return try entry(entryId)!
    }
    func updateEntry(_ id: String, _ input: EntryFields) throws -> Entry {
        guard var current = try entry(id) else { throw AppError(404, "Entry not found.") }
        let fields = try Store.validate(input)
        // Photos and a video belong to short entries only, so text can't grow past the short limit while media is attached.
        if !current.media.isEmpty && !Domain.fitsShort(fields.body) {
            throw AppError(409, "With photos or a video attached, the entry must stay under \(Domain.shortLimit) characters. Remove them to write a long entry.")
        }
        current.day = fields.day; current.body = fields.body; current.mood = fields.mood
        current.prompt = fields.prompt; current.starred = fields.starred
        current.place = fields.place; current.latitude = fields.latitude; current.longitude = fields.longitude
        current.weather = fields.weather; current.temperature = fields.temperature
        current.updatedAt = Clock.now()
        try write(current)
        return try entry(id)!
    }
    func setFlags(_ id: String, starred: Bool? = nil, archived: Bool? = nil) throws -> Entry {
        guard var current = try entry(id) else { throw AppError(404, "Entry not found.") }
        if let starred { current.starred = starred }
        if let archived { current.archived = archived }
        current.updatedAt = Clock.now()
        try write(current)
        return try entry(id)!
    }
    /// Permanent deletion is allowed only for archived entries; their media files go too.
    func deleteEntry(_ id: String) throws {
        guard let current = try entry(id) else { throw AppError(404, "Entry not found.") }
        guard current.archived else { throw AppError(409, "Archive the entry before deleting it permanently.") }
        try db.run("DELETE FROM entries WHERE id = ?", [.text(id)])
        for item in current.media { try? FileManager.default.removeItem(at: mediaURL(item)) }
    }

    func tagsJSON(_ tags: [String]) -> String { String(data: (try? JSONEncoder().encode(tags)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]" }
    static func whereValues(place: String?, latitude: Double?, longitude: Double?, weather: String?, temperature: Int?) -> [SQLValue] {
        [place.map { .text($0) } ?? .null, latitude.map { .real($0) } ?? .null, longitude.map { .real($0) } ?? .null,
         weather.map { .text($0) } ?? .null, temperature.map { .int(Int64($0)) } ?? .null]
    }
    private func write(_ entry: Entry) throws {
        try db.run("UPDATE entries SET journal_id = ?, day = ?, body = ?, mood = ?, tags = ?, starred = ?, archived = ?, prompt = ?, place = ?, latitude = ?, longitude = ?, weather = ?, temperature = ?, updated_at = ? WHERE id = ?",
                   [.text(entry.journalId), .text(entry.day), .text(entry.body), entry.mood.map { .int(Int64($0)) } ?? .null, .text(tagsJSON(Domain.extractTags(entry.body))),
                    .int(entry.starred ? 1 : 0), .int(entry.archived ? 1 : 0), entry.prompt.map { .text($0) } ?? .null]
                   + Store.whereValues(place: entry.place, latitude: entry.latitude, longitude: entry.longitude, weather: entry.weather, temperature: entry.temperature)
                   + [.text(entry.updatedAt), .text(entry.id)])
    }

    // MARK: Media (short entries only: up to three photos, or one video of at most two minutes)

    func mediaURL(_ item: MediaItem) -> URL { mediaDir.appendingPathComponent("\(item.id).\(item.ext)") }
    func mediaItem(_ id: String) throws -> (item: MediaItem, entryId: String)? {
        try db.row("SELECT * FROM media WHERE id = ?", [.text(id)]).map { (media(from: $0), $0["entry_id"]?.string ?? "") }
    }
    /// `data` is checked with MediaInspector (type from the bytes, video length from its header).
    func addMedia(_ entryId: String, data: Data) throws -> Entry {
        guard let entry = try entry(entryId) else { throw AppError(404, "Entry not found.") }
        let info = try MediaInspector.inspect(data)
        guard entry.kind == .short else { throw AppError(409, "Photos and video can only go on short entries (under \(Domain.shortLimit) characters).") }
        let photos = entry.media.filter { $0.type == "photo" }.count, hasVideo = entry.media.contains { $0.type == "video" }
        if info.type == "video" && !entry.media.isEmpty { throw AppError(409, "An entry can have one video or up to three photos, not both. Remove the current media first.") }
        if info.type == "photo" && hasVideo { throw AppError(409, "This entry already has a video. Remove it to add photos.") }
        if info.type == "photo" && photos >= Domain.maxPhotos { throw AppError(409, "An entry can have at most \(Domain.maxPhotos) photos.") }
        let item = MediaItem(id: UUID().uuidString.lowercased(), type: info.type, ext: info.ext, mime: info.mime, bytes: info.bytes, duration: info.duration,
                             position: entry.media.count, createdAt: Clock.now())
        try data.write(to: mediaURL(item), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try putMediaRow(entryId, item)
        try touch(entryId)
        return try self.entry(entryId)!
    }
    func removeMedia(_ id: String) throws -> Entry {
        guard let (item, entryId) = try mediaItem(id) else { throw AppError(404, "Photo or video not found.") }
        try db.run("DELETE FROM media WHERE id = ?", [.text(id)])
        try? FileManager.default.removeItem(at: mediaURL(item))
        try touch(entryId)
        return try entry(entryId)!
    }
    private func touch(_ entryId: String) throws { try db.run("UPDATE entries SET updated_at = ? WHERE id = ?", [.text(Clock.now()), .text(entryId)]) }
    func putMediaRow(_ entryId: String, _ item: MediaItem) throws {
        try db.run("""
            INSERT INTO media (id, entry_id, type, ext, mime, bytes, duration, position, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET entry_id = excluded.entry_id, position = excluded.position
            """, [.text(item.id), .text(entryId), .text(item.type), .text(item.ext), .text(item.mime), .int(Int64(item.bytes)),
                  item.duration.map { .real($0) } ?? .null, .int(Int64(item.position)), .text(item.createdAt)])
    }

    // MARK: Raw upserts used by the backup importer (inside its transaction)

    func put(_ journal: Journal) throws {
        try db.run("""
            INSERT INTO journals (id, original_title, title, created_at, updated_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET title = excluded.title, updated_at = excluded.updated_at
            """, [.text(journal.id), .text(journal.originalTitle), .text(journal.title), .text(journal.createdAt), .text(journal.updatedAt)])
    }
    /// Replaces an entry and its media list (files are written by the caller). Media rows no longer listed are removed.
    func put(_ entry: Entry) throws {
        try db.run("""
            INSERT INTO entries (id, journal_id, day, body, mood, tags, starred, archived, prompt, place, latitude, longitude, weather, temperature, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET journal_id = excluded.journal_id, day = excluded.day, body = excluded.body, mood = excluded.mood,
              tags = excluded.tags, starred = excluded.starred, archived = excluded.archived, prompt = excluded.prompt, place = excluded.place,
              latitude = excluded.latitude, longitude = excluded.longitude, weather = excluded.weather, temperature = excluded.temperature, updated_at = excluded.updated_at
            """, [.text(entry.id), .text(entry.journalId), .text(entry.day), .text(entry.body), entry.mood.map { .int(Int64($0)) } ?? .null,
                  .text(tagsJSON(Domain.extractTags(entry.body))), .int(entry.starred ? 1 : 0), .int(entry.archived ? 1 : 0), entry.prompt.map { .text($0) } ?? .null]
                  + Store.whereValues(place: entry.place, latitude: entry.latitude, longitude: entry.longitude, weather: entry.weather, temperature: entry.temperature)
                  + [.text(entry.createdAt), .text(entry.updatedAt)])
        let keep = Set(entry.media.map(\.id))
        for old in try db.rows("SELECT * FROM media WHERE entry_id = ?", [.text(entry.id)]).map(media(from:)) where !keep.contains(old.id) {
            try db.run("DELETE FROM media WHERE id = ?", [.text(old.id)])
            try? FileManager.default.removeItem(at: mediaURL(old))
        }
        for (position, item) in entry.media.enumerated() { var copy = item; copy.position = position; try putMediaRow(entry.id, copy) }
    }

    // MARK: AI notes (one per entry) and summaries (per day and per week). Both are derived and can be regenerated.

    private func json<T: Encodable>(_ value: T) -> String { String(data: (try? JSONEncoder().encode(value)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]" }
    private func note(from row: [String: SQLValue]) -> EntryNote {
        EntryNote(entryId: row["entry_id"]?.string ?? "", summary: row["summary"]?.string ?? "",
                  tags: (try? JSONDecoder().decode([String].self, from: Data((row["tags"]?.string ?? "[]").utf8))) ?? [],
                  media: (try? JSONDecoder().decode([NoteMedia].self, from: Data((row["media"]?.string ?? "[]").utf8))) ?? [],
                  source: row["source"]?.string ?? "", model: row["model"]?.string ?? "", createdAt: row["created_at"]?.string ?? "")
    }
    private func summary(from row: [String: SQLValue]) -> PeriodSummary {
        PeriodSummary(id: row["id"]?.string ?? "", journalId: row["journal_id"]?.string ?? "", period: row["period"]?.string ?? "",
                      start: row["start_day"]?.string ?? "", end: row["end_day"]?.string ?? "", text: row["text"]?.string ?? "",
                      entryCount: Int(row["entry_count"]?.int ?? 0), source: row["source"]?.string ?? "", model: row["model"]?.string ?? "",
                      hidden: row["hidden"]?.int == 1, createdAt: row["created_at"]?.string ?? "")
    }
    func note(_ entryId: String) throws -> EntryNote? { try db.row("SELECT * FROM notes WHERE entry_id = ?", [.text(entryId)]).map(note(from:)) }
    func notes(journal id: String) throws -> [String: EntryNote] {
        Dictionary(uniqueKeysWithValues: try db.rows("SELECT notes.* FROM notes JOIN entries ON entries.id = notes.entry_id WHERE entries.journal_id = ?", [.text(id)])
            .map(note(from:)).map { ($0.entryId, $0) })
    }
    func allNotes() throws -> [EntryNote] { try db.rows("SELECT * FROM notes ORDER BY entry_id").map(note(from:)) }
    @discardableResult func put(_ note: EntryNote) throws -> EntryNote {
        try db.run("""
            INSERT INTO notes (entry_id, summary, tags, media, source, model, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(entry_id) DO UPDATE SET summary = excluded.summary, tags = excluded.tags, media = excluded.media, source = excluded.source,
              model = excluded.model, created_at = excluded.created_at
            """, [.text(note.entryId), .text(note.summary), .text(tagsJSON(Domain.parseTags(note.tags))), .text(json(note.media)), .text(note.source), .text(note.model), .text(note.createdAt)])
        return try self.note(note.entryId)!
    }
    func summary(_ id: String) throws -> PeriodSummary? { try db.row("SELECT * FROM summaries WHERE id = ?", [.text(id)]).map(summary(from:)) }
    func summaries(journal id: String) throws -> [PeriodSummary] {
        try db.rows("SELECT * FROM summaries WHERE journal_id = ? ORDER BY start_day DESC, period", [.text(id)]).map(summary(from:))
    }
    func allSummaries() throws -> [PeriodSummary] { try db.rows("SELECT * FROM summaries ORDER BY id").map(summary(from:)) }
    @discardableResult func put(_ summary: PeriodSummary) throws -> PeriodSummary {
        try db.run("""
            INSERT INTO summaries (id, journal_id, period, start_day, end_day, text, entry_count, source, model, hidden, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET text = excluded.text, entry_count = excluded.entry_count, source = excluded.source, model = excluded.model,
              hidden = excluded.hidden, created_at = excluded.created_at
            """, [.text(summary.id), .text(summary.journalId), .text(summary.period), .text(summary.start), .text(summary.end), .text(summary.text),
                  .int(Int64(summary.entryCount)), .text(summary.source), .text(summary.model), .int(summary.hidden ? 1 : 0), .text(summary.createdAt)])
        return try self.summary(summary.id)!
    }
    /// Takes a weekly summary off the feed (it stays available to Ask AI).
    func hideSummary(_ id: String) throws {
        guard try summary(id) != nil else { throw AppError(404, "Summary not found.") }
        try db.run("UPDATE summaries SET hidden = 1 WHERE id = ?", [.text(id)])
    }
    func deleteSummary(_ id: String) throws { try db.run("DELETE FROM summaries WHERE id = ?", [.text(id)]) }
}
