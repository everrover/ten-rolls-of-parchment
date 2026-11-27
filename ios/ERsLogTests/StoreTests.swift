import XCTest
@testable import ERsLog

final class StoreTests: XCTestCase {
    private func store() throws -> Store { try Store(path: ":memory:") }

    func testStartsWithOneJournalAndEntryLifecycle() throws {
        let store = try store()
        let journals = try store.journals()
        XCTAssertEqual(journals.count, 1)
        XCTAssertEqual(journals[0].id, Domain.journalId("My Journal"))
        var fields = EntryFields(day: "2026-11-27"); fields.body = "Quiet day. #Calm #calm"; fields.mood = 4
        let entry = try store.createEntry(journal: journals[0].id, fields)
        XCTAssertEqual(entry.tags, ["calm"])
        XCTAssertEqual(entry.kind, .short)
        fields.body = String(repeating: "word ", count: 64) + "#later"
        let long = try store.updateEntry(entry.id, fields)
        XCTAssertEqual(long.kind, .long)
        XCTAssertEqual(long.tags, ["later"])
        XCTAssertEqual(entry.id, entry.id.lowercased())
        fields.mood = 9
        XCTAssertThrowsError(try store.updateEntry(entry.id, fields))
        XCTAssertThrowsError(try store.deleteEntry(entry.id)) { XCTAssertEqual(($0 as? AppError)?.status, 409) }
        _ = try store.setFlags(entry.id, archived: true)
        XCTAssertEqual(try store.archived().count, 1)
        try store.deleteEntry(entry.id)
        XCTAssertNil(try store.entry(entry.id))
    }

    func testJournalsRenameKeepsIdAndSelection() throws {
        let store = try store()
        let dreams = try store.createJournal("Dreams")
        XCTAssertThrowsError(try store.createJournal("  dreams "))
        let renamed = try store.renameJournal(dreams.id, title: "Night dreams")
        XCTAssertEqual(renamed.id, Domain.journalId("Dreams"))
        try store.selectJournal(dreams.id)
        XCTAssertEqual(try store.selectedJournalId(), dreams.id)
    }

    func testSettingsRoundTripAndTimestamps() throws {
        let store = try store()
        var settings = store.settings()
        XCTAssertEqual(settings.dailyGoal, 250)
        settings.dailyGoal = 640
        try store.save(settings)
        XCTAssertEqual(store.settings().dailyGoal, 640)
        XCTAssertNotNil(Clock.now().range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$"#, options: .regularExpression), "must match JS toISOString()")
    }

    @MainActor func testAppModelDraftAdoptsIdOnFirstSave() throws {
        let model = AppModel(store: try store())
        // There is no Today tab: a new entry opens in the feed's editor, dated today.
        XCTAssertEqual(model.tab, .entries)
        model.newEntry()
        let editing = try XCTUnwrap(model.path.first)
        XCTAssertNil(editing.id)
        XCTAssertEqual(editing.day, model.today)
        var fields = EntryFields(day: editing.day); fields.body = "Morning pages"
        let entry = try model.save(fields, id: nil, editingKey: editing.key)
        XCTAssertEqual(model.path.first?.id, entry.id)
        XCTAssertEqual(model.stats.todayWords, 2)
        XCTAssertEqual(model.stats.streak, 1)
    }
}

final class MediaTests: XCTestCase {
    static func mp4(_ seconds: Double, brand: String = "isom") -> Data {
        func box(_ type: String, _ body: Data) -> Data {
            var size = UInt32(8 + body.count).bigEndian
            return Data(bytes: &size, count: 4) + Data(type.utf8) + body
        }
        var mvhd = Data(count: 100)
        mvhd.replaceSubrange(12..<16, with: withUnsafeBytes(of: UInt32(1000).bigEndian) { Data($0) })
        mvhd.replaceSubrange(16..<20, with: withUnsafeBytes(of: UInt32((seconds * 1000).rounded()).bigEndian) { Data($0) })
        return box("ftyp", Data(brand.utf8) + Data(count: 8)) + box("mdat", Data(count: 64)) + box("moov", box("mvhd", mvhd))
    }
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 0xFF, 0xD9])

    func testInspectorMatchesWeb() throws {
        XCTAssertEqual(MediaInspector.sniff(Self.jpeg), "jpg")
        XCTAssertEqual(MediaInspector.sniff(Data([0, 0, 0, 24]) + Data("ftypheic".utf8) + Data(count: 16)), nil)
        XCTAssertEqual(MediaInspector.videoDuration(Self.mp4(95.5)), 95.5)
        XCTAssertEqual(MediaInspector.sniff(Self.mp4(3, brand: "qt  ")), "mov")
        XCTAssertThrowsError(try MediaInspector.inspect(Self.mp4(121)))
        // A real recording from Chrome's MediaRecorder (fragmented MP4), as the web capture uploads it.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/chrome-recording.mp4")
        var recorded = try Data(contentsOf: url)
        XCTAssertEqual(MediaInspector.videoDuration(recorded), 2.474)
        let at = recorded.range(of: Data("mvhd".utf8))!.lowerBound - recorded.startIndex
        recorded.replaceSubrange((at + 4 + 24)..<(at + 4 + 32), with: Data(count: 8))
        XCTAssertEqual(MediaInspector.videoDuration(recorded) ?? 0, 2.473, accuracy: 0.01, "length from the fragments when the header says 0")
    }

    @MainActor func testMediaPostOpensForCaption() throws {
        let model = AppModel(store: try Store(path: ":memory:"))
        try model.createMediaPost([Self.jpeg, Self.jpeg])
        let entry = try XCTUnwrap(model.entries.first)
        XCTAssertEqual(entry.media.count, 2)
        XCTAssertEqual(entry.body, "")
        XCTAssertEqual(model.tab, .entries)
        XCTAssertEqual(model.path.first?.id, entry.id)
        XCTAssertThrowsError(try model.createMediaPost([Self.jpeg, Self.mp4(5)]))
        XCTAssertEqual(model.entries.count, 1, "a failed post leaves nothing behind")
    }

    func testMediaRulesOnShortEntries() throws {
        let store = try Store(path: ":memory:")
        var fields = EntryFields(day: "2026-11-27"); fields.body = "Hello"
        let entry = try store.createEntry(journal: try store.selectedJournalId(), fields)
        for _ in 0..<3 { _ = try store.addMedia(entry.id, data: Self.jpeg) }
        XCTAssertThrowsError(try store.addMedia(entry.id, data: Self.jpeg))
        XCTAssertThrowsError(try store.addMedia(entry.id, data: Self.mp4(10)))
        fields.body = String(repeating: "x", count: 400)
        XCTAssertThrowsError(try store.updateEntry(entry.id, fields)) { XCTAssertEqual(($0 as? AppError)?.status, 409) }
        for item in try store.entry(entry.id)!.media { _ = try store.removeMedia(item.id) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.mediaDir.path).count, 0)
        let withVideo = try store.addMedia(entry.id, data: Self.mp4(60))
        XCTAssertEqual(withVideo.media.first?.duration, 60)
        let long = try store.createEntry(journal: try store.selectedJournalId(), fields)
        XCTAssertThrowsError(try store.addMedia(long.id, data: Self.jpeg))
        _ = try store.setFlags(entry.id, archived: true)
        try store.deleteEntry(entry.id)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.mediaDir.path).count, 0)
    }

    func testSchemaOneDatabaseMigrates() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("parchment-v1-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("parchment.sqlite").path
        do {
            let db = try Database(path: path)
            try db.exec("""
                CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                CREATE TABLE journals (id TEXT PRIMARY KEY, original_title TEXT NOT NULL, title TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
                CREATE TABLE entries (id TEXT PRIMARY KEY, journal_id TEXT NOT NULL REFERENCES journals(id), day TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '',
                  mood INTEGER, tags TEXT NOT NULL DEFAULT '[]', starred INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, prompt TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
                INSERT INTO meta VALUES ('schemaVersion', '1');
                """)
            let journal = Domain.journalId("My Journal")
            try db.run("INSERT INTO journals VALUES (?, 'My Journal', 'My Journal', '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')", [.text(journal)])
            try db.run("INSERT INTO entries VALUES ('44444444-4444-4444-8444-444444444444', ?, '2026-02-01', 'Snow', 'It snowed.', NULL, '[\"winter\"]', 0, 0, NULL, '2026-02-01T00:00:00.000Z', '2026-02-01T00:00:00.000Z')", [.text(journal)])
        }
        let store = try Store(path: path)
        let entry = try XCTUnwrap(try store.entry("44444444-4444-4444-8444-444444444444"))
        XCTAssertEqual(entry.body, "Snow\n\nIt snowed.\n\n#winter")
        XCTAssertEqual(entry.tags, ["winter"])
        XCTAssertEqual(store.meta("schemaVersion"), "2")
        XCTAssertTrue(FileManager.default.fileExists(atPath: path + ".before-v2.sqlite"))
        XCTAssertFalse(try store.db.rows("PRAGMA table_info(entries)").contains { $0["name"]?.string == "title" })
    }
}
