import SwiftUI
import LocalAuthentication

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var locked: Bool
    @State private var obscured = false
    @State private var dialog: JournalDialog?

    init(startLocked: Bool) { _locked = State(initialValue: startLocked) }

    enum JournalDialog: Identifiable { case new, rename; var id: Self { self } }

    var body: some View {
        let palette = model.palette
        TabView(selection: $model.tab) {
            NavigationStack(path: $model.path) {
                EntriesView()
                    .toolbar { journalMenu }
                    .navigationDestination(for: Editing.self) { editing in
                        EditorView(editing: editing, entry: editing.id.flatMap { id in model.entries.first { $0.id == id } })
                            .id("\(model.journalId):\(editing.key)")
                    }
            }
            // While the feed shows today's posts the first tab reads "Today" with a sun; otherwise "Entries".
            .tabItem {
                let onToday = model.feedOnToday && model.tab == .entries
                Label(onToday ? "Today" : Tab.entries.label, systemImage: onToday ? "sun.max" : Tab.entries.symbol)
            }
            .tag(Tab.entries)

            NavigationStack { SearchView().toolbar { journalMenu } }
                .tabItem { Label(Tab.search.label, systemImage: Tab.search.symbol) }.tag(Tab.search)

            NavigationStack { StatsView().toolbar { journalMenu } }
                .tabItem { Label(Tab.stats.label, systemImage: Tab.stats.symbol) }.tag(Tab.stats)

            NavigationStack { ArchiveView().toolbar { journalMenu } }
                .tabItem { Label(Tab.archive.label, systemImage: Tab.archive.symbol) }.tag(Tab.archive)

            NavigationStack { SettingsView() }
                .tabItem { Label(Tab.settings.label, systemImage: Tab.settings.symbol) }.tag(Tab.settings)
        }
        .tint(palette.primaryFill)
        .environment(\.palette, palette)
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .overlay(alignment: .bottom) {
            if let toast = model.toast { ToastView(toast: toast) { model.toast = nil }.padding(.bottom, 64).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .overlay { if locked || obscured { LockView(locked: locked, unlock: unlock).environment(\.palette, palette) } }
        .overlay { SplashView().environment(\.palette, palette) }
        .sheet(item: $dialog) { mode in JournalSheet(mode: mode).environmentObject(model).environment(\.palette, palette) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                obscured = false
                model.refreshDay()
                if locked { unlock() }
            case .inactive: obscured = model.appLock
            case .background: if model.appLock { locked = true }
            @unknown default: break
            }
        }
        .task { if locked { unlock() } }
        // Summaries: make what is due (AI notes, daily and weekly summaries) while the app is open — on launch, when it
        // comes back, and every 15 minutes. Nothing runs while automatic summaries are off or no model is available.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.runSummaries()
                try? await Task.sleep(for: .seconds(15 * 60))
            }
        }
        .onOpenURL { url in
            // erslog://today, erslog://entries, erslog://stats, erslog://entry/<id>
            guard url.scheme == "erslog" else { return }
            switch url.host {
            case "today", "entries": model.tab = .entries
            case "search": model.tab = .search
            case "stats": model.tab = .stats
            case "entry": if let entry = model.entries.first(where: { $0.id == url.lastPathComponent }) { model.open(entry) }
            default: break
            }
        }
    }

    private func unlock() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your journal") { success, _ in
            Task { @MainActor in if success { locked = false } }
        }
    }

    @ToolbarContentBuilder private var journalMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Journal", selection: Binding(get: { model.journalId }, set: { model.selectJournal($0) })) {
                    ForEach(model.journals) { Text($0.title).tag($0.id) }
                }
                Divider()
                Button { dialog = .new } label: { Label("New journal…", systemImage: "plus") }
                Button { dialog = .rename } label: { Label("Rename journal…", systemImage: "pencil") }
            } label: {
                HStack(spacing: 8) {
                    BrandMark(size: 26)
                    Text(model.journal?.title ?? Brand.name).font(Fonts.text(15, bold: true)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
            }
            .accessibilityLabel("Journal: \(model.journal?.title ?? ""). Change journal")
        }
    }
}

struct JournalSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let mode: RootView.JournalDialog
    @State private var title = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Dreams, Travel, Work log…", text: $title)
                if mode == .rename { Text("Renaming keeps every entry; the journal keeps its original identity for backups.").font(Fonts.text(13)).foregroundStyle(palette.muted) }
                if let error { Text(error).foregroundStyle(palette.danger) }
            }
            .navigationTitle(mode == .new ? "New journal" : "Rename journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .new ? "Create" : "Rename") {
                        do { if mode == .new { try model.createJournal(title) } else { try model.renameJournal(title) }; dismiss() }
                        catch { self.error = (error as? AppError)?.message ?? error.localizedDescription }
                    }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .tint(palette.emphasis)
        .presentationDetents([.medium])
        .onAppear { if mode == .rename { title = model.journal?.title ?? "" } }
    }
}

/// Covers the journal while locked, and in the app switcher when the lock is on.
struct LockView: View {
    @Environment(\.palette) private var palette
    let locked: Bool
    let unlock: () -> Void
    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                BrandMark(size: 72)
                Text(Brand.name).font(Fonts.serif(22, bold: true)).foregroundStyle(palette.emphasis)
                if locked { Button { unlock() } label: { Label("Unlock", systemImage: "lock.open") }.themedButton(.primary) }
            }
        }
    }
}
