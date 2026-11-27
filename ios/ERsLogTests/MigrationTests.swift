import XCTest
@testable import ERsLog

final class MigrationTests: XCTestCase {
    private func fixture() throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/web-export.zip")
        return try Data(contentsOf: url)
    }

    func testImportsWebAppExport() throws {
        let store = try Store(path: ":memory:")
        let backup = try Migration.read(try fixture())
        let summary = try Migration.importBackup(backup, into: store, applySettings: true, importCredentials: false)
        XCTAssertEqual(summary.journalsAdded, 1)   // "My Journal" already exists here with the same id
        XCTAssertEqual(summary.entriesAdded, 4)
        XCTAssertEqual(summary.mediaAdded, 2)
        let journals = try store.journals()
        XCTAssertEqual(Set(journals.map(\.title)), ["My Journal", "Travel"])
        let web = try store.entries(journal: Domain.journalId("My Journal")).first!
        XCTAssertEqual(web.body, "Written in the **browser**. #Web #calm")
        XCTAssertEqual(web.tags, ["web", "calm"])
        XCTAssertEqual(web.media.first?.type, "photo")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.mediaURL(web.media[0]).path))
        XCTAssertTrue(web.starred)
        XCTAssertEqual(web.prompt, "What surprised you today?")
        // Version 3: place and weather, the AI note and the weekly summary come along.
        XCTAssertEqual(web.place, "Lisbon")
        XCTAssertEqual(web.latitude, 38.72226)
        XCTAssertEqual(web.weather, "rainy")
        XCTAssertEqual(web.temperature, 14)
        XCTAssertEqual(summary.notesAdded, 1)
        XCTAssertEqual(summary.summariesAdded, 1)
        XCTAssertEqual(try store.note(web.id)?.media.first?.text, "A grey window.")
        let week = try store.summaries(journal: Domain.journalId("My Journal")).first
        XCTAssertEqual([week?.period, week?.start, week?.end], ["week", "2026-11-23", "2026-11-29"])
        XCTAssertFalse(store.settings().autoSummaries)
        XCTAssertEqual(store.settings().askBudget, 4000)
        XCTAssertEqual(store.settings().weekSystem, "Web weekly prompt")
        let travel = try store.entries(journal: Domain.journalId("Travel"))
        XCTAssertEqual(travel.first { $0.body.hasPrefix("Lisbon") }?.media.first?.duration, 42)
        XCTAssertEqual(travel.filter { $0.kind == .long }.count, 1)
        XCTAssertEqual(try store.archived().count, 1)
        XCTAssertEqual(store.settings().dailyGoal, 640)
        XCTAssertEqual(store.settings().shareTwitterPrompt, "Web prompt: {{text}}")
        XCTAssertEqual(store.settings().modelToken, "", "credentials need their own opt-in")
        let again = try Migration.importBackup(try Migration.read(try fixture()), into: store)
        XCTAssertEqual(again.entriesKept, 4)
    }

    func testRoundTripNewerEditWins() throws {
        let phone = try Store(path: ":memory:"), other = try Store(path: ":memory:")
        var fields = EntryFields(day: "2026-11-26"); fields.body = "v1 #sea"
        let entry = try phone.createEntry(journal: try phone.selectedJournalId(), fields)
        _ = try phone.addMedia(entry.id, data: MediaTests.jpeg)
        let first = try Migration.importBackup(try Migration.read(try Migration.export(phone)), into: other)
        XCTAssertEqual(first.mediaAdded, 1)
        Thread.sleep(forTimeInterval: 0.01)
        fields.body = "v2 elsewhere #sea"
        _ = try other.updateEntry(entry.id, fields)
        let summary = try Migration.importBackup(try Migration.read(try Migration.export(other, includeMedia: false)), into: phone)
        XCTAssertEqual(summary.entriesUpdated, 1)
        XCTAssertEqual(try phone.entry(entry.id)?.body, "v2 elsewhere #sea")
        XCTAssertEqual(try phone.entry(entry.id)?.media.count, 1, "a backup without media keeps the local photo")
    }

    func testExportShapeAndCredentialOptIn() throws {
        let store = try Store(path: ":memory:")
        var settings = store.settings(); settings.modelToken = "secret"; try store.save(settings)
        let files = try Zip.read(try Migration.export(store), limits: .init(allowedNames: ["manifest.json", "erslog.json"], maxEntries: 2, maxTotalUncompressed: 1 << 20))
        let payload = try JSONSerialization.jsonObject(with: files["erslog.json"]!) as! [String: Any]
        XCTAssertNil((payload["settings"] as! [String: Any])["modelToken"])
        let manifest = try JSONSerialization.jsonObject(with: files["manifest.json"]!) as! [String: Any]
        XCTAssertEqual(manifest["format"] as? String, "erslog")
        XCTAssertEqual(manifest["application"] as? String, "ERsLog")
        let withToken = try Zip.read(try Migration.export(store, includeCredentials: true), limits: .init(allowedNames: ["manifest.json", "erslog.json"], maxEntries: 2, maxTotalUncompressed: 1 << 20))
        XCTAssertEqual(((try JSONSerialization.jsonObject(with: withToken["erslog.json"]!) as! [String: Any])["settings"] as! [String: Any])["modelToken"] as? String, "secret")
    }

    func testRejectsUnexpectedFilesAndForgedIdsBeforeWriting() throws {
        let store = try Store(path: ":memory:")
        let extra = Zip.write([("manifest.json", Data("{}".utf8)), ("parchment.json", Data("{}".utf8)), ("../evil.txt", Data("x".utf8))])
        XCTAssertThrowsError(try Migration.read(extra))
        let manifest = try JSONSerialization.data(withJSONObject: ["application": "TenRollsOfParchment", "format": "parchment", "version": 2])
        let journal: [String: Any] = ["id": Domain.journalId("Old"), "originalTitle": "Old", "title": "Old", "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-01T00:00:00.000Z"]
        let mediaId = "22222222-2222-4222-8222-222222222222"
        let fake = try JSONSerialization.data(withJSONObject: ["journals": [journal], "entries": [["id": "33333333-3333-4333-8333-333333333333", "journalId": Domain.journalId("Old"), "day": "2026-01-03",
            "body": "Hi", "mood": NSNull(), "starred": false, "archived": false, "prompt": NSNull(), "createdAt": "2026-01-03T00:00:00.000Z", "updatedAt": "2026-01-03T00:00:00.000Z",
            "media": [["id": mediaId, "type": "photo", "ext": "jpg", "createdAt": "2026-01-03T00:00:00.000Z"]]]]])
        XCTAssertThrowsError(try Migration.read(Zip.write([("manifest.json", manifest), ("media/\(mediaId).jpg", Data("not a jpeg".utf8)), ("parchment.json", fake)])))
        let payload = try JSONSerialization.data(withJSONObject: ["journals": [["id": String(repeating: "f", count: 64), "originalTitle": "Evil", "title": "Evil",
                                                                               "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-01T00:00:00.000Z"]], "entries": []])
        XCTAssertThrowsError(try Migration.read(Zip.write([("manifest.json", manifest), ("parchment.json", payload)]))) {
            XCTAssertTrue(($0 as? AppError)?.message.contains("does not match") == true)
        }
        XCTAssertEqual(try store.journals().count, 1)
    }

    func testOldBackupsStillImport() throws {
        // A version 2 backup made before the rename (TenRollsOfParchment / parchment.json), with a goal outside today's options.
        let store = try Store(path: ":memory:")
        let manifest = try JSONSerialization.data(withJSONObject: ["application": "TenRollsOfParchment", "format": "parchment", "version": 2])
        let journal: [String: Any] = ["id": Domain.journalId("Old"), "originalTitle": "Old", "title": "Old", "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-01T00:00:00.000Z"]
        let payload = try JSONSerialization.data(withJSONObject: ["journals": [journal], "entries": [], "settings": ["dailyGoal": 400, "showPrompts": true]])
        let summary = try Migration.importBackup(try Migration.read(Zip.write([("manifest.json", manifest), ("parchment.json", payload)])), into: store, applySettings: true)
        XCTAssertEqual(summary.journalsAdded, 1)
        XCTAssertEqual(store.settings().dailyGoal, 250, "an old free-form goal is ignored")
    }

    func testImportsVersionOneBackup() throws {
        let store = try Store(path: ":memory:")
        let manifest = try JSONSerialization.data(withJSONObject: ["application": "TenRollsOfParchment", "format": "parchment", "version": 1])
        let journal: [String: Any] = ["id": Domain.journalId("Old"), "originalTitle": "Old", "title": "Old", "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-01T00:00:00.000Z"]
        let payload = try JSONSerialization.data(withJSONObject: ["journals": [journal], "entries": [["id": "11111111-1111-4111-8111-111111111111", "journalId": Domain.journalId("Old"),
            "day": "2026-01-02", "title": "New year", "body": "Fresh start.", "mood": NSNull(), "tags": ["hope"], "starred": false, "archived": false, "prompt": NSNull(),
            "createdAt": "2026-01-02T00:00:00.000Z", "updatedAt": "2026-01-02T00:00:00.000Z"]]])
        _ = try Migration.importBackup(try Migration.read(Zip.write([("manifest.json", manifest), ("parchment.json", payload)])), into: store)
        let entry = try XCTUnwrap(try store.entry("11111111-1111-4111-8111-111111111111"))
        XCTAssertEqual(entry.body, "New year\n\nFresh start.\n\n#hope")
        XCTAssertEqual(entry.tags, ["hope"])
    }

    /// Set TEST_RUNNER_ERSLOG_EXPORT_PATH to write an iOS export for the web importer check.
    func testWritesExportForWebCheckWhenAsked() throws {
        guard let path = ProcessInfo.processInfo.environment["ERSLOG_EXPORT_PATH"] else { throw XCTSkip("ERSLOG_EXPORT_PATH not set") }
        let store = try Store(path: ":memory:")
        var fields = EntryFields(day: "2026-11-27"); fields.body = "Written on iOS. #ios"; fields.mood = 5
        fields.place = "Cascais"; fields.latitude = 38.69; fields.longitude = -9.42; fields.weather = "windy"; fields.temperature = 15
        let journalId = try store.selectedJournalId()
        let entry = try store.createEntry(journal: journalId, fields)
        _ = try store.addMedia(entry.id, data: MediaTests.mp4(30))
        try store.put(EntryNote(entryId: entry.id, summary: "Made on iOS.", tags: ["ios"], media: [], source: Summaries.noteSource(entry), model: "Apple on-device model", createdAt: Clock.now()))
        try store.put(PeriodSummary(id: Store.summaryId("day", journalId: journalId, start: "2026-11-27"), journalId: journalId, period: "day", start: "2026-11-27", end: "2026-11-27",
                                    text: "A windy day.", entryCount: 1, source: "00000000", model: "Apple on-device model", hidden: false, createdAt: Clock.now()))
        try Migration.export(store).write(to: URL(fileURLWithPath: path))
    }
}
