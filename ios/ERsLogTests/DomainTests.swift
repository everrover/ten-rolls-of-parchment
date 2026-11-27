import XCTest
@testable import ERsLog

/// The same expected values as test/domain.test.js, so both apps agree.
final class DomainTests: XCTestCase {
    func testNormalizeAndWordCount() {
        XCTAssertEqual(Domain.normalize("  Ｍy   Journal "), "my journal")
        XCTAssertEqual(Domain.wordCount("Don't stop — well-known 42 cafés!"), 5)
        XCTAssertEqual(Domain.wordCount(""), 0)
    }
    func testFnvAndDailyPrompt() {
        XCTAssertEqual(Domain.fnv1a(""), 0x811C_9DC5)
        XCTAssertEqual(Domain.fnv1a("prompt:2026-11-27"), 1_064_510_962)
        XCTAssertEqual(Domain.prompts.count, 60, "prompts.json from ../shared must be bundled")
        XCTAssertEqual(Domain.dailyPrompt("2026-11-27"), Domain.prompts[Int(1_064_510_962 % 60)])
        XCTAssertNotEqual(Domain.dailyPrompt("2026-11-27", shift: 1), Domain.dailyPrompt("2026-11-27"))
    }
    func testJournalIdMatchesWeb() {
        // The web app's journalIdOf('My Journal') (sha256 of "my journal").
        XCTAssertEqual(Domain.journalId(" My  Journal"), "614eb1c91b1bde9a2db22940e7322181aec11ce9470d97a93dee2f34382fb36d")
    }
    func testTags() {
        XCTAssertEqual(Domain.parseTags("#Work, travel ,work,, Late  Night"), ["work", "travel", "late night"])
        XCTAssertEqual(Domain.parseTags((0..<20).map { "t\($0)" }).count, 12)
    }
    func testDaysAndStreaks() {
        XCTAssertEqual(Domain.addDays("2026-02-28", 1), "2026-03-01")
        XCTAssertFalse(Domain.validDay("2026-02-30"))
        let days = ["2026-11-25": 10, "2026-11-26": 5, "2026-11-20": 1, "2026-11-21": 1, "2026-11-22": 1, "2026-11-23": 1]
        XCTAssertEqual(Domain.currentStreak(days, today: "2026-11-27"), 2)
        XCTAssertEqual(Domain.currentStreak(days.merging(["2026-11-27": 3]) { $1 }, today: "2026-11-27"), 3)
        XCTAssertEqual(Domain.currentStreak(days, today: "2026-11-28"), 0)
        XCTAssertEqual(Domain.longestStreak(days.merging(["2026-11-24": 1]) { $1 }), 7)
        XCTAssertTrue(Domain.onThisDay("2025-11-27", today: "2026-11-27"))
        XCTAssertFalse(Domain.onThisDay("2026-11-27", today: "2026-11-27"))
    }
    func testLevels() {
        XCTAssertEqual([0, 100, 125, 249, 250].map { Domain.level(words: $0, goal: 250) }, [.none, .some, .partial, .partial, .all])
        XCTAssertEqual(Domain.level(words: 3, goal: 0), .all)
    }
    func testExcerptSearchFileName() {
        XCTAssertEqual(Domain.excerpt("# Title\n\n**Bold** and [a link](https://x.y) here"), "Title Bold and a link here")
        var entry = Entry(id: "x", journalId: "j", day: "2026-11-27", body: "Rainy walk. Met *Sam* at the café #walks", mood: nil, tags: ["walks"],
                          starred: false, archived: false, prompt: nil, createdAt: "", updatedAt: "")
        XCTAssertTrue(Domain.matches(entry, query: "sam café"))
        XCTAssertTrue(Domain.matches(entry, query: "#walks"))
        XCTAssertFalse(Domain.matches(entry, query: "#walk"))
        entry.body = "A Rainy Walk! and more"
        XCTAssertEqual(Domain.fileName(entry), "2026-11-27-a-rainy-walk-and-more.md")
    }
    func testInlineTagsKindsAndLegacyMerge() {
        XCTAssertEqual(Domain.extractTags("# Heading\nLovely #Walks and #late-night-tea, C# page/#x &#39; ##dup #walks #2026 #tag-"), ["walks", "late-night-tea", "2026", "tag"])
        XCTAssertEqual(Domain.charCount("héllo 👋🏽"), 8)
        XCTAssertEqual(Domain.kind(String(repeating: "x", count: 319)), .short)
        XCTAssertEqual(Domain.kind(String(repeating: "x", count: 320)), .long)
        XCTAssertEqual(Domain.kind(String(repeating: "👋", count: 319)), .short)
        XCTAssertEqual(Domain.mergeLegacyText(title: "Trip", body: "Saw the sea #travel", tags: ["travel", "Late Night"]), "Trip\n\nSaw the sea #travel\n\n#late-night")
        let photo = MediaItem(id: "a", type: "photo", ext: "jpg", mime: "image/jpeg", bytes: 1, duration: nil, position: 0, createdAt: "")
        XCTAssertEqual(Domain.mediaSummary([photo, photo]), "2 photos")
        XCTAssertEqual(Domain.mediaSummary([MediaItem(id: "v", type: "video", ext: "mp4", mime: "video/mp4", bytes: 1, duration: 44.6, position: 0, createdAt: "")]), "a 45-second video")
    }
    func testSharePromptAndCleanup() {
        let entry = Entry(id: "x", journalId: "j", day: "2026-11-27", body: "Coffee by the window. #slowmornings", mood: 5, tags: ["slowmornings"],
                          starred: false, archived: false, prompt: nil, createdAt: "", updatedAt: "")
        let parts = Share.prompt(entry, platform: .twitter, settings: Settings())
        XCTAssertTrue(parts.system.contains("X (Twitter)"))
        XCTAssertTrue(parts.prompt.contains("mood: great"))
        XCTAssertTrue(parts.prompt.contains("#slowmornings"))
        var custom = Settings(); custom.shareInstagramPrompt = "No placeholder"
        XCTAssertTrue(Share.prompt(entry, platform: .instagram, settings: custom).prompt.hasSuffix("Note:\nCoffee by the window. #slowmornings"))
        XCTAssertEqual(Share.clean("Caption: \"Rain and coffee.\""), "Rain and coffee.")
        XCTAssertEqual(Share.intentURL("a b#c")?.absoluteString, "https://twitter.com/intent/tweet?text=a%20b%23c")
    }
    func testHeatmapWeeks() {
        let weeks = Domain.heatmapWeeks(today: "2026-11-27", weeks: 2)
        XCTAssertEqual(weeks[0][0], "2026-11-16")
        XCTAssertEqual(weeks[1][4], "2026-11-27")
        XCTAssertNil(weeks[1][5])
    }
    func testMarkdownBlocks() {
        XCTAssertEqual(MarkdownText.blocks("# Hi\n\n- one\n2. two\n> quote\npara\nline\n```\ncode\n```"),
                       [.heading(1, "Hi"), .bullet("one"), .numbered("2", "two"), .quote("quote"), .paragraph("para\nline"), .code("code")])
    }
    func testBrandPathParses() {
        let rect = CGRect(x: 0, y: 0, width: 24, height: 24)
        for d in Brand.rolls + Brand.sheet + [Brand.vane, Brand.shaft, Brand.ink] { XCTAssertFalse(SVGPath(d: d).path(in: rect).isEmpty) }
    }

    func testFeedCaptionMatchesWeb() {
        let short = Domain.caption("# Hi\n\n**Bold** line  one\n\n\n\nnext #tag")
        XCTAssertEqual(short.text, "Hi\n\nBold line one\n\nnext #tag")
        XCTAssertFalse(short.more)
        let long = Domain.caption(String(repeating: "word ", count: 80))
        XCTAssertTrue(long.more)
        XCTAssertEqual(long.text.count, 319)
        XCTAssertTrue(long.text.hasSuffix("word"))
        XCTAssertFalse(Domain.caption(String(repeating: "x", count: 320)).more)
    }
    func testStatsRanges() {
        XCTAssertEqual(Domain.lastDays("2026-11-27"), ["2026-11-21", "2026-11-22", "2026-11-23", "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27"])
        let feb = Domain.monthWeeks("2026-02-10")
        XCTAssertEqual(feb.count, 5)
        XCTAssertEqual(Array(feb[0].suffix(2)), [nil, "2026-02-01"])
        XCTAssertNil(feb[4][6])
        XCTAssertEqual(Domain.monthWeeks("2026-11-27").count, 6)
        XCTAssertEqual(Domain.addMonths("2026-01-31", 1), "2026-02-01")
        XCTAssertEqual(Domain.addMonths("2026-01-15", -1), "2025-12-01")
    }

    func testSearchCommands() {
        XCTAssertEqual(SearchCommand("/prompt"), .prompt)
        XCTAssertEqual(SearchCommand("/ask what made me happy?"), .ask("what made me happy?"))
        XCTAssertEqual(SearchCommand("?  rainy days"), .ask("rainy days"))
        XCTAssertEqual(SearchCommand("/"), .menu)
        XCTAssertEqual(SearchCommand(" coffee #rain "), .search("coffee #rain"))
        XCTAssertEqual(SearchCommand("/ask x").searchText, "")
    }
    func testAskPicksMatchingEntries() {
        func entry(_ day: String, _ body: String, mood: Int? = nil) -> Entry {
            Entry(id: day, journalId: "j", day: day, body: body, mood: mood, tags: Domain.extractTags(body), starred: false, archived: false, prompt: nil, createdAt: day, updatedAt: day)
        }
        let entries = [entry("2026-11-26", "Coffee by the window, felt calm. #rain", mood: 4), entry("2026-11-25", "Busy day at work, meetings.")]
        XCTAssertEqual(Ask.terms("When was I calm?"), ["calm"])
        XCTAssertEqual(Ask.select(entries, question: "When was I calm?").map(\.id), ["2026-11-26"])
        XCTAssertEqual(Ask.select(entries, question: "What did I do?").count, 2, "no matches: newest entries")
        XCTAssertEqual(Ask.select(entries, question: "What did I do?", budget: 10).count, 1)
        let prompt = Ask.prompt([entries[0]], question: " When was I calm? ")
        XCTAssertTrue(prompt.contains("· mood: good]\nCoffee by the window, felt calm. #rain"))
        XCTAssertTrue(prompt.hasSuffix("Question: When was I calm?"))
    }
    func testGoalOptions() throws {
        XCTAssertEqual(Settings.goalOptions, [250, 320, 640, 1000])
        let stored = try JSONDecoder().decode(Settings.self, from: Data(#"{"dailyGoal": 400, "dictionaryLookups": true}"#.utf8))
        XCTAssertEqual(stored.dailyGoal, 250)
        XCTAssertEqual(stored.askSystem, AskPrompts.system)
    }
}
