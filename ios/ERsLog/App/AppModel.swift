import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case entries, search, stats, archive, settings
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String { ["entries": "book.closed", "search": "magnifyingglass", "stats": "chart.bar", "archive": "archivebox", "settings": "gearshape"][rawValue]! }
}

/// What the editor is showing: an existing entry or a new draft. `key` stays the same when a draft is first saved.
struct Editing: Equatable, Hashable {
    var key: String
    var id: String?
    var day: String
    var prompt: String?
}

/// All state and actions; the counterpart of `components/use-app.js` plus the web API handlers.
@MainActor
final class AppModel: ObservableObject {
    let store: Store
    @Published var journals: [Journal] = []
    @Published var journalId = ""
    @Published var entries: [Entry] = []
    @Published var settings = Settings()
    @Published var today = Domain.localDay()
    @Published var tab: Tab = .entries
    /// The feed is showing today's posts: the first tab then reads "Today" with a sun.
    @Published var feedOnToday = false
    @Published var path: [Editing] = []
    @Published var toast: Toast?
    @Published var dayFilter: String?   // Entries filtered to one day (from Stats)
    @Published var capturing = false
    @Published var palette = ThemePreference.palette
    @Published var appLock = Preferences.bool("app-lock")
    /// Weekly summaries posted to the feed (this journal, not hidden).
    @Published var summaries: [PeriodSummary] = []
    /// The Ask AI conversation in the Search tab.
    @Published var chat: [ChatTurn] = []
    @Published var summarizing = false
    /// Add the current location to new entries (per device).
    @Published var geotag = Preferences.bool("geotag")
    private var seq = 0

    struct Toast: Equatable, Identifiable { let id = UUID(); var message: String; var error = false }
    struct ChatTurn: Equatable, Identifiable {
        let id = UUID()
        var question: String
        var answer: Ask.Answer?
        var error: String?
        var pending: Bool { answer == nil && error == nil }
    }

    init(store: Store) {
        self.store = store
        reload()
    }

    static func live() -> AppModel {
        do { return AppModel(store: try Store()) } catch { fatalError("Could not open the journal database: \(error.localizedDescription)") }
    }

    var journal: Journal? { journals.first { $0.id == journalId } }
    var live: [Entry] { entries.filter { !$0.archived } }
    var stats: JournalStats { Domain.stats(entries, today: today, goal: settings.dailyGoal) }

    func notify(_ message: String, error: Bool = false) { toast = Toast(message: message, error: error) }
    func fail(_ error: Error) { notify((error as? AppError)?.message ?? error.localizedDescription, error: true) }

    func reload() {
        do {
            journals = try store.journals()
            journalId = try store.selectedJournalId()
            entries = try store.entries(journal: journalId)
            settings = store.settings()
            loadSummaries()
        } catch { fail(error) }
    }
    func loadSummaries() { summaries = ((try? store.summaries(journal: journalId)) ?? []).filter { $0.period == "week" && !$0.hidden } }

    func refreshDay() {
        let now = Domain.localDay()
        if now != today { today = now }
    }

    // MARK: Navigation

    private func nextKey(_ day: String) -> String { seq += 1; return "new:\(day):\(seq)" }
    func open(_ entry: Entry) { tab = .entries; path = [Editing(key: "entry:\(entry.id)", id: entry.id, day: entry.day)] }
    func replaceOpen(_ entry: Entry) { path = [Editing(key: "entry:\(entry.id)", id: entry.id, day: entry.day)] }
    func newEntry(day: String? = nil, prompt: String? = nil) {
        tab = .entries
        path = [Editing(key: nextKey(day ?? today), id: nil, day: day ?? today, prompt: prompt)]
    }

    // MARK: Journals

    func selectJournal(_ id: String) {
        do {
            try store.selectJournal(id)
            journalId = id
            entries = try store.entries(journal: id)
            loadSummaries()
            chat = []
            path = []
        } catch { fail(error) }
    }
    func createJournal(_ title: String) throws {
        let made = try store.createJournal(title)
        journals = try store.journals()
        selectJournal(made.id)
        notify("Created “\(made.title)”.")
    }
    func renameJournal(_ title: String) throws {
        _ = try store.renameJournal(journalId, title: title)
        journals = try store.journals()
        notify("Journal renamed.")
    }

    // MARK: Entries

    private func upsert(_ entry: Entry) {
        guard entry.journalId == journalId else { entries.removeAll { $0.id == entry.id }; return }
        entries.removeAll { $0.id == entry.id }
        entries.append(entry)
        entries.sort(by: Domain.ordered)
    }
    /// Saves editor fields: creates the entry on first save, updates it afterwards. Returns the stored entry.
    func save(_ fields: EntryFields, id: String?, editingKey: String) throws -> Entry {
        let entry = try id.map { try store.updateEntry($0, fields) } ?? store.createEntry(journal: journalId, fields)
        upsert(entry)
        if id == nil {
            if let index = path.firstIndex(where: { $0.key == editingKey }) { path[index].id = entry.id }
        }
        return entry
    }
    func toggleStar(_ entry: Entry) {
        do { upsert(try store.setFlags(entry.id, starred: !entry.starred)) } catch { fail(error) }
    }
    func archive(_ id: String) {
        do {
            upsert(try store.setFlags(id, archived: true))
            path.removeAll { $0.id == id }
            notify("Entry archived. Restore it from Archive.")
        } catch { fail(error) }
    }
    func restore(_ entry: Entry) {
        do { upsert(try store.setFlags(entry.id, archived: false)); notify("Entry restored.") } catch { fail(error) }
    }
    func deletePermanently(_ entry: Entry) {
        do { try store.deleteEntry(entry.id); entries.removeAll { $0.id == entry.id }; notify("Entry deleted permanently.") } catch { fail(error) }
    }
    func archivedEntries() -> [Entry] { (try? store.archived()) ?? [] }

    // MARK: Media (short entries only)

    func addMedia(_ entryId: String, data: Data) throws {
        upsert(try store.addMedia(entryId, data: data))
    }
    func removeMedia(_ item: MediaItem) {
        do { upsert(try store.removeMedia(item.id)) } catch { fail(error) }
    }
    func mediaURL(_ item: MediaItem) -> URL { store.mediaURL(item) }

    /// A media-first post: today's entry is created with the prepared photos or video, then opened for the caption.
    func createMediaPost(_ files: [Data]) throws {
        let entry = try store.createEntry(journal: journalId, EntryFields(day: today))
        do {
            for data in files { _ = try store.addMedia(entry.id, data: data) }
        } catch {
            if let made = try? store.setFlags(entry.id, archived: true) { try? store.deleteEntry(made.id) }
            throw error
        }
        let stored = try store.entry(entry.id)!
        upsert(stored)
        open(stored)
        notify("Post created. Add a caption.")
    }

    // MARK: Ask AI chat, AI notes and summaries

    func ask(_ question: String) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !chat.contains(where: \.pending) else { return }
        let history = chat.compactMap { turn in turn.answer.map { Ask.Turn(question: turn.question, answer: $0.text) } }.suffix(6)
        let turn = ChatTurn(question: text)
        chat.append(turn)
        let result: Result<Ask.Answer, Error>
        do { result = .success(try await Ask.ask(text, history: Array(history), store: store, journalId: journalId, settings: settings, today: today)) }
        catch { result = .failure(error) }
        guard let index = chat.firstIndex(where: { $0.id == turn.id }) else { return }
        switch result {
        case .success(let answer): chat[index].answer = answer
        case .failure(let error): chat[index].error = (error as? AppError)?.message ?? error.localizedDescription
        }
    }
    func newChat() { chat = [] }

    func note(_ entryId: String) -> EntryNote? { try? store.note(entryId) }
    func isStale(_ note: EntryNote, entryId: String) -> Bool { (try? store.entry(entryId)).flatMap { $0 }.map { Summaries.noteSource($0) != note.source } ?? false }
    func makeNote(_ entryId: String) async throws -> EntryNote {
        guard let entry = try store.entry(entryId) else { throw AppError(404, "Entry not found.") }
        guard !entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !entry.media.isEmpty else { throw AppError(400, "Write something first.") }
        guard !settings.modelUrl.isEmpty || OnDeviceModel.isSelected(settings.modelId) || OnDeviceModel.isReady else {
            throw AppError(400, "Connect a model (or turn on Apple Intelligence) in Settings to make AI notes.")
        }
        return try await Summaries.makeNote(store: store, settings: settings, model: try await ModelClient.resolve(settings), entry: entry)
    }

    var canSummarize: Bool { !settings.modelUrl.isEmpty || OnDeviceModel.isSelected(settings.modelId) || OnDeviceModel.isReady }
    /// Makes what is due (AI notes, daily and weekly summaries). Called on launch, when the app comes back, every
    /// 15 minutes while open, and from Settings (`manual`). Does nothing while automatic summaries are off unless manual.
    @discardableResult
    func runSummaries(manual: Bool = false) async -> Summaries.RunResult {
        guard manual || (settings.autoSummaries && canSummarize), !summarizing else { return Summaries.RunResult(reason: summarizing ? "Already summarizing." : nil) }
        summarizing = true
        defer { summarizing = false; loadSummaries() }
        do { return try await Summaries.run(store: store, settings: settings, today: today, limit: manual ? 20 : 6, manual: manual) }
        catch { return Summaries.RunResult(reason: (error as? AppError)?.message ?? error.localizedDescription) }
    }
    func hideSummary(_ summary: PeriodSummary) {
        do { try store.hideSummary(summary.id); loadSummaries(); notify("Weekly summary removed from the feed. Ask AI still uses it.") } catch { fail(error) }
    }
    func setGeotag(_ on: Bool) { geotag = on; Preferences.set(on, "geotag") }

    // MARK: Settings

    func update(_ change: (inout Settings) -> Void) {
        var next = settings
        change(&next)
        do { try store.save(next); settings = next } catch { fail(error) }
    }
    func setTheme(_ value: String) { ThemePreference.value = value; palette = ThemePreference.palette }
    func setAccent(_ value: String) { ThemePreference.accent = value; palette = ThemePreference.palette }
    func setAppLock(_ on: Bool) { appLock = on; Preferences.set(on, "app-lock") }

    // MARK: Backups

    func exportBackup(includeCredentials: Bool, includeMedia: Bool) throws -> URL {
        let data = try Migration.export(store, includeCredentials: includeCredentials, includeMedia: includeMedia)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("erslog-\(Domain.localDay()).zip")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
    func importBackup(_ url: URL, applySettings: Bool, importCredentials: Bool) throws -> Migration.Summary {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes?[.size] as? Int, size > Migration.zipLimit { throw AppError(400, "Backup ZIP is larger than 1 GB.") }
        let backup = try Migration.read(try Data(contentsOf: url, options: .mappedIfSafe))
        let summary = try Migration.importBackup(backup, into: store, applySettings: applySettings, importCredentials: applySettings && importCredentials)
        reload()
        path = []
        return summary
    }
}
