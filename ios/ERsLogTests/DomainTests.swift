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
    func testAskFiltersMatchTheWeb() {
        let today = "2026-11-27"
        let parse = { (text: String) in Ask.parse(text, today: today) }
        XCTAssertEqual(parse("What made me happy?").filters, Ask.Filters())
        XCTAssertEqual(Ask.scopeLabel(parse("What made me happy?").filters), "Last 7 days (up to 24 entries)")
        let wide = parse("What did I do in the last 3 months mood:great,good weather:rain place:\"New York\" #Travel?")
        XCTAssertEqual(wide.question, "What did I do in the last 3 months #Travel?")
        XCTAssertEqual([wide.filters.from, wide.filters.to, wide.filters.range], ["2026-08-30", today, "last 3 months"])
        XCTAssertEqual(wide.filters.moods, [5, 4])
        XCTAssertEqual(wide.filters.weather, ["rainy"])
        XCTAssertEqual(wide.filters.place, "new york")
        XCTAssertEqual(wide.filters.tags, ["travel"])
        XCTAssertEqual(Ask.scopeLabel(wide.filters), "Last 3 months · mood: great, good · rainy · new york · #travel")
        XCTAssertEqual([parse("how was last week").filters.from, parse("this week?").filters.from, parse("this month").filters.from, parse("this year").filters.from],
                       ["2026-11-21", "2026-11-23", "2026-11-01", "2026-01-01"])
        XCTAssertEqual([parse("trips in 2025").filters.from, parse("trips in 2025").filters.to], ["2025-01-01", "2025-12-31"])
        XCTAssertEqual([parse("yesterday?").filters.from, parse("last 2 years").filters.from], ["2026-11-26", "2024-11-28"])
        XCTAssertEqual(Ask.scopeLabel(parse("#work").filters), "All time · #work")
        XCTAssertEqual(Ask.scopeLabel(parse("What happened this month mood:okay?").filters), "This month · mood: okay")
        XCTAssertEqual(Ask.budget(0, maxContext: 8192), 16384)
        XCTAssertEqual(Ask.budget(0, maxContext: nil), 8000)
        XCTAssertEqual(Ask.budget(4000, maxContext: 8192), 4000)
        XCTAssertEqual(Ask.budget(0, maxContext: 4096, onDevice: true), 2500)
        XCTAssertEqual(Ask.historyText([.init(question: "a", answer: "b"), .init(question: "c", answer: "d")], budget: 20), "User: c\nAssistant: d")
        // Follow-ups keep the conversation's scope.
        let month = parse("this month").filters
        XCTAssertEqual(Ask.scopeLabel(Ask.followUp(parse("why?").filters, previous: month)), "This month")
        XCTAssertEqual(Ask.scopeLabel(Ask.followUp(parse("and weather:rainy").filters, previous: month)), "This month · rainy")
        XCTAssertEqual(Ask.scopeLabel(Ask.followUp(parse("in 2025 then?").filters, previous: month)), "2025")
    }

    func testAskContextUsesSummariesAndNotesWithinBudget() {
        func entry(_ day: String, _ body: String, weather: String? = nil, archived: Bool = false) -> Entry {
            Entry(id: "\(day)-\(body.count)", journalId: "j", day: day, body: body, mood: nil, tags: [], starred: false, archived: archived, prompt: nil,
                  weather: weather, createdAt: "\(day)T10:00:00.000Z", updatedAt: "\(day)T10:00:00.000Z")
        }
        let today = "2026-11-27"
        let entries = [entry("2026-11-27", String(repeating: "Today ", count: 100)), entry("2026-11-26", "Market day"), entry("2026-11-18", "Rainy walk", weather: "rainy"),
                       entry("2026-11-17", "Work"), entry("2026-11-10", "Old"), entry("2026-11-01", "Older", archived: true)]
        let recent = Ask.context(entries: entries, notes: [:], summaries: [], filters: Ask.parse("hi", today: today).filters, today: today, budget: 8000)
        XCTAssertEqual([recent.coverage.entries, recent.coverage.full], [2, 2])
        func summary(_ period: String, _ start: String, _ end: String, _ text: String) -> PeriodSummary {
            PeriodSummary(id: "\(period):j:\(start)", journalId: "j", period: period, start: start, end: end, text: text, entryCount: 1, source: "", model: "", hidden: false, createdAt: "")
        }
        let summaries = [summary("week", "2026-11-16", "2026-11-22", "A wet week."), summary("day", "2026-11-10", "2026-11-10", "An old day.")]
        let notes = ["2026-11-26-10": EntryNote(entryId: "2026-11-26-10", summary: "Bought figs.", tags: [], media: [NoteMedia(id: "m", text: "Not described.", described: false)], source: "", model: "", createdAt: "")]
        let wide = Ask.context(entries: entries, notes: notes, summaries: summaries, filters: Ask.parse("last month", today: today).filters, today: today, budget: 1000)
        XCTAssertEqual(wide.coverage, Ask.Coverage(entries: 5, full: 1, notes: 1, days: 1, weeks: 1, omitted: 0))
        XCTAssertTrue(wide.blocks[1].hasSuffix("AI note]\nBought figs."))
        XCTAssertTrue(wide.blocks[2].contains("weekly summary of 2 entries]\nA wet week."))
        XCTAssertTrue(wide.blocks[3].contains("daily summary of 1 entry]\nAn old day."))
        let wet = Ask.context(entries: entries, notes: [:], summaries: summaries, filters: Ask.parse("weather:rainy last month", today: today).filters, today: today, budget: 8000)
        XCTAssertEqual([wet.coverage.entries, wet.coverage.full], [1, 1])
        XCTAssertEqual(wet.sources.first?.day, "2026-11-18")
        let prompt = Ask.prompt(wide, question: "How was it?", scope: "Last month", history: [.init(question: "Hi", answer: "Hello")], budget: 1000)
        XCTAssertTrue(prompt.hasSuffix("Scope: Last month · 5 entries.\n\nConversation so far:\nUser: Hi\nAssistant: Hello\n\nQuestion: How was it?"))
    }

    func testSummaryHelpersMatchTheWeb() {
        let entry = Entry(id: "a", journalId: "j", day: "2026-11-27", body: "Hi", mood: 4, tags: [], starred: false, archived: false, prompt: nil, place: "Porto",
                          weather: "sunny", temperature: 21, media: [MediaItem(id: "m1", type: "photo", ext: "jpg", mime: "image/jpeg", bytes: 1, duration: nil, position: 0, createdAt: "")],
                          createdAt: "", updatedAt: "2026-11-27T10:00:00.000Z")
        var other = entry; other.id = "0"
        XCTAssertEqual(Summaries.noteSource(entry), "1f91d2ad")
        XCTAssertEqual(Summaries.periodSource([entry, other]), "9d20b142")
        XCTAssertEqual(Summaries.parseNoteReply("**Summary:** A walk.\nTags: Sea, #long walk").summary, "A walk.")
        XCTAssertEqual(Summaries.parseNoteReply("**Summary:** A walk.\nTags: Sea, #long walk").tags, ["sea", "long-walk"])
        XCTAssertEqual(Summaries.parseNoteReply("Just text").summary, "Just text")
        XCTAssertEqual(Summaries.weekLabel(start: "2026-11-23", end: "2026-11-29"), "23–29 November 2026")
        XCTAssertEqual(Summaries.weekLabel(start: "2026-11-30", end: "2026-12-06"), "30 November – 6 December 2026")
        XCTAssertTrue(Summaries.videoFits(bytes: 9000, maxContext: 8192))
        XCTAssertFalse(Summaries.videoFits(bytes: 30000, maxContext: 8192))
        XCTAssertFalse(Summaries.videoFits(bytes: 10, maxContext: nil))
        XCTAssertEqual(Domain.placeLine(entry), "Porto · ☀️ Sunny 21°")
        XCTAssertEqual(Domain.weekStart("2026-11-29"), "2026-11-23")
    }

    func testPendingSummaryWork() {
        func entry(_ id: String, _ day: String) -> Entry {
            Entry(id: id, journalId: "j", day: day, body: "x", mood: nil, tags: [], starred: false, archived: false, prompt: nil, createdAt: day, updatedAt: day)
        }
        let entries = [entry("c", "2026-11-27"), entry("b", "2026-11-24"), entry("a", "2026-11-23"), entry("z", "2026-10-01")]
        let jobs = Summaries.pendingWork(entries, notes: [:], summaries: [:], today: "2026-11-27")
        XCTAssertEqual(jobs, [.note(entryId: "a"), .note(entryId: "b"), .note(entryId: "c"), .day("2026-11-23"), .day("2026-11-24")])
        let later = Summaries.pendingWork(entries, notes: [:], summaries: [:], today: "2026-11-30")
        XCTAssertTrue(later.contains(.week(start: "2026-11-23", end: "2026-11-29")))
        let stale = PeriodSummary(id: "day:j:2026-11-20", journalId: "j", period: "day", start: "2026-11-20", end: "2026-11-20", text: "", entryCount: 0, source: "", model: "", hidden: false, createdAt: "")
        XCTAssertTrue(Summaries.pendingWork(entries, notes: [:], summaries: ["day:2026-11-20": stale], today: "2026-11-27").contains(.drop(key: "day:2026-11-20", id: stale.id)))
    }
    func testGoalOptions() throws {
        XCTAssertEqual(Settings.goalOptions, [250, 320, 640, 1000])
        let stored = try JSONDecoder().decode(Settings.self, from: Data(#"{"dailyGoal": 400, "dictionaryLookups": true}"#.utf8))
        XCTAssertEqual(stored.dailyGoal, 250)
        XCTAssertEqual(stored.askSystem, AskPrompts.system)
    }
}
