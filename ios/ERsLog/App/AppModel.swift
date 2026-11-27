import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case today, entries, stats, archive, settings
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String { ["today": "sun.max", "entries": "book.closed", "stats": "chart.bar", "archive": "archivebox", "settings": "gearshape"][rawValue]! }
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
    @Published var tab: Tab = .today
    @Published var todayEditing: Editing
    @Published var path: [Editing] = []
    @Published var toast: Toast?
    @Published var dayFilter: String?   // Entries filtered to one day (from Stats)
    @Published var capturing = false
    @Published var palette = ThemePreference.palette
    @Published var appLock = Preferences.bool("app-lock")
    private var seq = 0

    struct Toast: Equatable, Identifiable { let id = UUID(); var message: String; var error = false }

    init(store: Store) {
        self.store = store
        todayEditing = Editing(key: "new:boot", id: nil, day: Domain.localDay())
        reload()
        openToday()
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
        } catch { fail(error) }
    }

    func refreshDay() {
        let now = Domain.localDay()
        if now != today { today = now; if todayEditing.id == nil { openToday() } }
    }

    // MARK: Navigation

    private func nextKey(_ day: String) -> String { seq += 1; return "new:\(day):\(seq)" }
    func openToday() {
        if let first = live.filter({ $0.day == today }).sorted(by: { $0.createdAt < $1.createdAt }).first {
            todayEditing = Editing(key: "entry:\(first.id)", id: first.id, day: first.day)
        } else { todayEditing = Editing(key: nextKey(today), id: nil, day: today) }
    }
    func open(_ entry: Entry) { tab = .entries; path = [Editing(key: "entry:\(entry.id)", id: entry.id, day: entry.day)] }
    func replaceOpen(_ entry: Entry) { path = [Editing(key: "entry:\(entry.id)", id: entry.id, day: entry.day)] }
    func newEntry(day: String? = nil, prompt: String? = nil) {
        tab = .entries
        path = [Editing(key: nextKey(day ?? today), id: nil, day: day ?? today, prompt: prompt)]
    }
    func newEntryToday() { todayEditing = Editing(key: nextKey(today), id: nil, day: today); tab = .today }
    func openFromToday(_ entry: Entry) { todayEditing = Editing(key: "entry:\(entry.id)", id: entry.id, day: entry.day) }

    // MARK: Journals

    func selectJournal(_ id: String) {
        do {
            try store.selectJournal(id)
            journalId = id
            entries = try store.entries(journal: id)
            path = []
            openToday()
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
            if todayEditing.key == editingKey { todayEditing.id = entry.id }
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
            if todayEditing.id == id { openToday() }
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ten-rolls-of-parchment-\(Domain.localDay()).zip")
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
        openToday()
        return summary
    }
}
