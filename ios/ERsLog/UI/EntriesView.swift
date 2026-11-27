import SwiftUI

/// The feed: one column of Instagram-style posts, newest first, grouped by month.
struct EntriesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var shown = 20
    @State private var panel: Panel?
    @State private var promptShift = 0

    /// What shows under the search bar: a writing prompt, an answer in progress, an answer, or an error.
    enum Panel: Equatable { case prompt, asking(String), answer(Ask.Answer), failed(String, String) }

    enum Filter: String, CaseIterable, Identifiable { case all = "All", starred = "Starred", onThisDay = "On this day"; var id: String { rawValue } }

    private var filtered: [Entry] {
        model.live.filter { entry in
            (filter != .starred || entry.starred) && (filter != .onThisDay || Domain.onThisDay(entry.day, today: model.today))
                && (model.dayFilter == nil || entry.day == model.dayFilter) && Domain.matches(entry, query: SearchCommand(query).searchText)
        }
    }
    private var tags: [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in model.live { for tag in entry.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(14).map { ($0.key, $0.value) }
    }
    private var groups: [(String, [Entry])] {
        var result: [(String, [Entry])] = []
        for entry in filtered.prefix(shown) {
            let key = Domain.monthKey(entry.day)
            if result.last?.0 == key { result[result.count - 1].1.append(entry) } else { result.append((key, [entry])) }
        }
        return result
    }
    private func toggle(tag: String) {
        var parts = query.split(separator: " ").map(String.init)
        if let index = parts.firstIndex(of: "#\(tag)") { parts.remove(at: index) } else { parts.append("#\(tag)") }
        query = parts.joined(separator: " ")
    }

    /// Runs what the search text asks for: /prompt shows a prompt; /ask … or ?… asks the model.
    private func run() {
        switch SearchCommand(query) {
        case .prompt: panel = .prompt; query = ""
        case .ask(let question): ask(question)
        case .search(let text): if !text.isEmpty { ask(text) }
        case .menu: break
        }
    }
    private func ask(_ question: String) {
        guard !question.isEmpty else { model.notify("Type a question after /ask, for example: /ask what made me happy this month?"); return }
        panel = .asking(question)
        let entries = model.entries, settings = model.settings
        Task {
            do { panel = .answer(try await Ask.ask(question, entries: entries, settings: settings)) }
            catch { panel = .failed(question, (error as? AppError)?.message ?? error.localizedDescription) }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Button { panel = .prompt } label: { Label("Prompt", systemImage: "pencil.and.scribble") }.themedButton(small: true)
                    Button { run() } label: { Label("Ask AI", systemImage: "sparkles") }.themedButton(.primary, small: true)
                        .disabled(SearchCommand(query) == .search("") || SearchCommand(query) == .menu)
                    Spacer()
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Prompt and Ask AI. You can also type /prompt or /ask in the search field.")
                if let panel { panelView(panel) }
                Picker("Filter", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                if !tags.isEmpty {
                    Flow(spacing: 6) { ForEach(tags, id: \.0) { tag, count in Chip(text: "#\(tag) \(count)", on: query.split(separator: " ").contains(Substring("#\(tag)"))) { toggle(tag: tag) } } }
                }
                if let day = model.dayFilter {
                    HStack { Text("Showing \(Domain.formatDay(day))").font(Fonts.text(14)); Button("Show all days") { model.dayFilter = nil }.font(Fonts.text(14)).foregroundStyle(palette.accentInk) }
                }
                if filtered.isEmpty { empty }
                ForEach(groups, id: \.0) { key, entries in
                    Eyebrow(Domain.formatMonth(key)).padding(.top, 8)
                    ForEach(entries) { entry in
                        PostCard(entry: entry)
                            .contextMenu {
                                Button { model.open(entry) } label: { Label("Open", systemImage: "pencil") }
                                Button { model.toggleStar(entry) } label: { Label(entry.starred ? "Unstar" : "Star", systemImage: "star") }
                                Button(role: .destructive) { model.archive(entry.id) } label: { Label("Archive", systemImage: "archivebox") }
                            }
                    }
                }
                if filtered.count > shown {
                    Button("Show more (\(filtered.count - shown) left)") { shown += 20 }.themedButton().frame(maxWidth: .infinity)
                }
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas)
        .searchable(text: $query, prompt: "Search · /prompt · /ask a question")
        .searchSuggestions {
            switch SearchCommand(query) {
            case .search(let text) where !text.isEmpty:
                Label("Ask AI: “\(text)”", systemImage: "sparkles").searchCompletion("/ask \(text)")
            case .search, .menu:
                Label("/prompt — a writing prompt for today", systemImage: "pencil.and.scribble").searchCompletion("/prompt")
                Label("/ask — ask your journal a question", systemImage: "sparkles").searchCompletion("/ask ")
            case .prompt, .ask: EmptyView()
            }
        }
        .onSubmit(of: .search) { run() }
        .onChange(of: query) { _, value in if SearchCommand(value) == .prompt { panel = .prompt; query = "" } }
        .navigationTitle("Entries")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.newEntry() } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel("New entry")
            }
        }
    }

    @ViewBuilder private func panelView(_ panel: Panel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                switch panel {
                case .prompt: Eyebrow("Prompt")
                case .answer(let answer): Eyebrow("Ask AI · \(answer.model)")
                default: Eyebrow("Ask AI")
                }
                Spacer()
                Button { self.panel = nil } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Close")
            }
            switch panel {
            case .prompt:
                let prompt = Domain.dailyPrompt(model.today, shift: promptShift)
                Text(prompt).font(Fonts.serif(19)).italic().foregroundStyle(palette.ink)
                HStack {
                    Button { self.panel = nil; model.newEntry(prompt: prompt) } label: { Label("Write about this", systemImage: "pencil") }.themedButton(.primary, small: true)
                    Button("Another prompt") { promptShift += 1 }.themedButton(small: true)
                }
            case .asking(let question):
                HStack(spacing: 10) { ProgressView(); Text("Asking your model about “\(question)”…").font(Fonts.text(14)).foregroundStyle(palette.muted) }
            case .failed(_, let message):
                Text(message).font(Fonts.text(14)).foregroundStyle(palette.danger)
                Button("Open Settings") { model.tab = .settings }.font(Fonts.text(14)).foregroundStyle(palette.accentInk)
            case .answer(let answer):
                Text(answer.question).font(Fonts.text(15, bold: true))
                MarkdownText(text: answer.text)
                if !answer.entries.isEmpty {
                    Flow(spacing: 6) {
                        Eyebrow("From")
                        ForEach(answer.entries.prefix(12)) { entry in Chip(text: Domain.formatDay(entry.day, weekday: false)) { model.open(entry) } }
                    }
                }
                Text("Answered by your own model from \(answer.entries.count) matching entr\(answer.entries.count == 1 ? "y" : "ies"). Check important details in the entries themselves.")
                    .font(Fonts.text(12)).foregroundStyle(palette.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette, radius: 12, border: palette.highlightLine)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            if model.live.isEmpty {
                Text("No entries yet. The first page is the hardest.").font(Fonts.serif(17))
                Button { model.tab = .today } label: { Label("Write today’s entry", systemImage: "pencil") }.themedButton(.primary)
            } else {
                Text("No entries match.").font(Fonts.serif(17))
                if filter == .onThisDay { Text("Entries written on \(Domain.formatDay(model.today, weekday: false, year: false)) in earlier years appear here.").font(Fonts.text(13)).foregroundStyle(palette.muted) }
            }
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}
