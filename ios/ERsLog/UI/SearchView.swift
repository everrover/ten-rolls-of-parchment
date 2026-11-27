import SwiftUI

/// Search tab: plain text and #tags find entries; /prompt gives a writing prompt; /ask … or ?… (or Ask AI) starts or
/// continues a chat with your model about your journal. Commands never filter the results.
struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var shown = 20
    @State private var showPrompt = false
    @State private var promptShift = 0
    @State private var followUp = ""
    @FocusState private var followUpFocused: Bool

    private var text: String { SearchCommand(query).searchText }
    private var results: [Entry] { text.isEmpty ? [] : model.live.filter { Domain.matches($0, query: text) } }
    private var tags: [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in model.live { for tag in entry.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(24).map { ($0.key, $0.value) }
    }
    private func toggle(tag: String) {
        var parts = text.split(separator: " ").map(String.init)
        if let index = parts.firstIndex(of: "#\(tag)") { parts.remove(at: index) } else { parts.append("#\(tag)") }
        query = parts.joined(separator: " ")
        shown = 20
    }

    /// Runs what the search text asks for: /prompt shows a prompt; /ask … or ?… asks the model.
    private func run() {
        switch SearchCommand(query) {
        case .prompt: showPrompt = true; query = ""
        case .ask(let question): ask(question)
        case .search(let text): if !text.isEmpty { ask(text) }
        case .menu: break
        }
    }
    private func ask(_ question: String) {
        guard !question.isEmpty else { model.notify("Type a question after /ask, for example: /ask what made me happy this month?"); return }
        showPrompt = false
        query = ""
        Task { await model.ask(question) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Button { showPrompt = true } label: { Label("Prompt", systemImage: "pencil.and.scribble") }.themedButton(small: true)
                    Button { run() } label: { Label("Ask AI", systemImage: "sparkles") }.themedButton(.primary, small: true)
                        .disabled(SearchCommand(query) == .search("") || SearchCommand(query) == .menu || model.chat.contains(where: \.pending))
                    Spacer()
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Prompt and Ask AI. You can also type /prompt or /ask in the search field.")
                if showPrompt { promptView }
                if !model.chat.isEmpty { chatView }
                if !tags.isEmpty {
                    Flow(spacing: 6) { ForEach(tags, id: \.0) { tag, count in Chip(text: "#\(tag) \(count)", on: text.split(separator: " ").contains(Substring("#\(tag)"))) { toggle(tag: tag) } } }
                }
                if text.isEmpty {
                    Text("Type words or #tags to find entries. /prompt gives a writing prompt; /ask followed by a question (or start with ?) asks your local AI about your journal.")
                        .font(Fonts.text(14)).foregroundStyle(palette.muted)
                } else {
                    Text(results.isEmpty ? "No entries match." : "\(results.count) entr\(results.count == 1 ? "y" : "ies") found").font(Fonts.text(14)).foregroundStyle(palette.muted)
                    ForEach(results.prefix(shown)) { entry in PostCard(entry: entry) }
                    if results.count > shown {
                        Button("Show more (\(results.count - shown) left)") { shown += 20 }.themedButton().frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas)
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search · /prompt · /ask a question")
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
        .onChange(of: query) { _, value in shown = 20; if SearchCommand(value) == .prompt { showPrompt = true; query = "" } }
    }

    private var promptView: some View {
        let prompt = Domain.dailyPrompt(model.today, shift: promptShift)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Eyebrow("Prompt")
                Spacer()
                Button { showPrompt = false } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Close")
            }
            Text(prompt).font(Fonts.serif(19)).italic().foregroundStyle(palette.ink)
            HStack {
                Button { showPrompt = false; model.newEntry(prompt: prompt) } label: { Label("Write about this", systemImage: "pencil") }.themedButton(.primary, small: true)
                Button("Another prompt") { promptShift += 1 }.themedButton(small: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette, radius: 12, border: palette.highlightLine)
    }

    /// The Ask AI conversation: each answer shows its scope and the entries it used; follow-ups keep the context.
    private var chatView: some View {
        let pending = model.chat.contains(where: \.pending)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Ask AI", systemImage: "bubble.left.and.text.bubble.right").font(Fonts.mono(11, bold: true)).foregroundStyle(palette.muted)
                Spacer()
                Button("New chat") { model.newChat() }.themedButton(small: true).disabled(pending)
            }
            ForEach(model.chat) { turn in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Spacer(minLength: 40)
                        Text(turn.question).font(Fonts.text(15)).foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(palette.highlight, in: UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 4, topTrailingRadius: 14))
                    }
                    if turn.pending {
                        HStack(spacing: 8) { ProgressView(); Text("Thinking…").font(Fonts.text(14)).foregroundStyle(palette.muted) }
                    } else if let error = turn.error {
                        Text(error).font(Fonts.text(14)).foregroundStyle(palette.danger)
                        if !model.canSummarize { Button("Open Settings") { model.tab = .settings }.font(Fonts.text(14)).foregroundStyle(palette.accentInk) }
                    } else if let answer = turn.answer {
                        MarkdownText(text: answer.text)
                        Flow(spacing: 6) {
                            Text(answer.scope).font(Fonts.text(12, bold: true)).padding(.horizontal, 9).padding(.vertical, 3)
                                .overlay(Capsule().stroke(palette.line))
                            Text("\(Self.coverage(answer.coverage)) · \(answer.model)").font(Fonts.text(12)).foregroundStyle(palette.muted)
                        }
                        if !answer.entries.isEmpty {
                            Flow(spacing: 6) {
                                ForEach(answer.entries.prefix(12)) { entry in Chip(text: Domain.formatDay(entry.day, weekday: false)) { model.open(entry) } }
                                if answer.entries.count > 12 { Text("+\(answer.entries.count - 12) more").font(Fonts.text(12)).foregroundStyle(palette.muted) }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("Ask a follow-up…", text: $followUp)
                    .field(palette).focused($followUpFocused).submitLabel(.send)
                    .onSubmit(sendFollowUp)
                Button { sendFollowUp() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 26)) }
                    .foregroundStyle(palette.accentInk).disabled(followUp.trimmingCharacters(in: .whitespaces).isEmpty || pending)
                    .accessibilityLabel("Ask")
            }
            Text("By default the last 7 days (up to 24 entries). Narrow or widen it in the question: last 3 months, this year, in 2025, mood:great, weather:rainy, place:Lisbon, #tags. Your model answers from your entries, their AI notes and summaries; check important details in the entries.")
                .font(Fonts.text(12)).foregroundStyle(palette.muted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette, radius: 12, border: palette.highlightLine)
    }

    private func sendFollowUp() {
        let text = followUp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.chat.contains(where: \.pending) else { return }
        followUp = ""
        Task { await model.ask(text) }
    }

    static func coverage(_ coverage: Ask.Coverage) -> String {
        guard coverage.entries > 0 else { return "No entries in scope" }
        let parts = ["\(coverage.full) in full", coverage.notes > 0 ? "\(coverage.notes) via AI notes" : "",
                     coverage.days > 0 ? "\(coverage.days) daily summar\(coverage.days == 1 ? "y" : "ies")" : "",
                     coverage.weeks > 0 ? "\(coverage.weeks) weekly summar\(coverage.weeks == 1 ? "y" : "ies")" : "",
                     coverage.omitted > 0 ? "\(coverage.omitted) left out to fit" : ""].filter { !$0.isEmpty }
        return "\(coverage.entries) entr\(coverage.entries == 1 ? "y" : "ies"): " + parts.joined(separator: ", ")
    }
}
