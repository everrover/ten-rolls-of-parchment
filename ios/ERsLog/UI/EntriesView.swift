import SwiftUI

/// Tracks where each post sits in the feed's scroll space, so the first tab can say "Today" while today's posts are on top.
private struct PostOffsets: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) { value.merge(nextValue()) { $1 } }
}

/// The feed (first tab): one column of Instagram-style posts, newest first, grouped by month. Writing — today's entry
/// included — happens in the editor (New entry, camera, or tapping a post). Search lives in its own tab.
struct EntriesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var filter = Filter.all
    @State private var shown = 20

    enum Filter: String, CaseIterable, Identifiable { case all = "All", starred = "Starred", onThisDay = "On this day"; var id: String { rawValue } }

    private var filtered: [Entry] {
        model.live.filter { entry in
            (filter != .starred || entry.starred) && (filter != .onThisDay || Domain.onThisDay(entry.day, today: model.today))
                && (model.dayFilter == nil || entry.day == model.dayFilter)
        }
    }
    /// A post in the feed: an entry, or a weekly summary posted at the end of its week (only in "All", not for one day).
    enum Item: Identifiable {
        case entry(Entry), week(PeriodSummary)
        var id: String { switch self { case .entry(let entry): entry.id; case .week(let summary): summary.id } }
        var day: String { switch self { case .entry(let entry): entry.day; case .week(let summary): summary.end } }
        var isWeek: Bool { if case .week = self { return true }; return false }
    }
    private var items: [Item] {
        let posts = filtered.map(Item.entry)
        guard filter == .all, model.dayFilter == nil else { return posts }
        return (posts + model.summaries.map(Item.week)).enumerated().sorted { a, b in
            a.element.day != b.element.day ? a.element.day > b.element.day : a.element.isWeek != b.element.isWeek ? a.element.isWeek : a.offset < b.offset
        }.map(\.element)
    }
    private var groups: [(String, [Item])] {
        var result: [(String, [Item])] = []
        for item in items.prefix(shown) {
            let key = Domain.monthKey(item.day)
            if result.last?.0 == key { result[result.count - 1].1.append(item) } else { result.append((key, [item])) }
        }
        return result
    }

    /// The post at the top of the screen decides: from today → "Today" with a sun, otherwise "Entries".
    private func updateToday(_ offsets: [String: CGFloat]) {
        let visible = offsets.filter { $0.value > -40 }.min { $0.value < $1.value }
        let onToday = visible.flatMap { item in model.live.first { $0.id == item.key } }?.day == model.today
        if model.feedOnToday != onToday { model.feedOnToday = onToday }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Picker("Filter", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                if let day = model.dayFilter {
                    HStack { Text("Showing \(Domain.formatDay(day))").font(Fonts.text(14)); Button("Show all days") { model.dayFilter = nil }.font(Fonts.text(14)).foregroundStyle(palette.accentInk) }
                }
                if filtered.isEmpty { empty }
                ForEach(groups, id: \.0) { key, items in
                    Eyebrow(Domain.formatMonth(key)).padding(.top, 8)
                    ForEach(items) { item in
                        switch item {
                        case .week(let summary): WeekPostCard(summary: summary)
                        case .entry(let entry): post(entry)
                        }
                    }
                }
                if items.count > shown {
                    Button("Show more (\(items.count - shown) left)") { shown += 20 }.themedButton().frame(maxWidth: .infinity)
                }
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .coordinateSpace(name: "feed")
        .onPreferenceChange(PostOffsets.self) { offsets in updateToday(offsets) }
        .onDisappear { model.feedOnToday = false }
        .background(palette.canvas)
        .navigationTitle(model.feedOnToday ? "Today" : "Entries")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                CaptureButton()
                Button { model.newEntry() } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel("New entry")
            }
        }
    }

    private func post(_ entry: Entry) -> some View {
        PostCard(entry: entry)
            // The post's bottom edge in the feed's coordinate space.
            .background(GeometryReader { proxy in Color.clear.preference(key: PostOffsets.self, value: [entry.id: proxy.frame(in: .named("feed")).maxY - 90]) })
            .contextMenu {
                Button { model.open(entry) } label: { Label("Open", systemImage: "pencil") }
                Button { model.toggleStar(entry) } label: { Label(entry.starred ? "Unstar" : "Star", systemImage: "star") }
                Button(role: .destructive) { model.archive(entry.id) } label: { Label("Archive", systemImage: "archivebox") }
            }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            if model.live.isEmpty {
                Text("No entries yet. The first page is the hardest.").font(Fonts.serif(17))
                Button { model.newEntry() } label: { Label("Write today’s entry", systemImage: "pencil") }.themedButton(.primary)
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

/// A weekly summary made by your model, posted to the feed when the week is over.
struct WeekPostCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    let summary: PeriodSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Week in review", systemImage: "sparkles").font(Fonts.mono(11, bold: true)).foregroundStyle(palette.emphasis)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(palette.highlight, in: Capsule())
                Text(Summaries.weekLabel(start: summary.start, end: summary.end)).font(Fonts.mono(12)).foregroundStyle(palette.muted)
                Spacer()
                Button { model.hideSummary(summary) } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Remove from feed")
            }
            MarkdownText(text: summary.text)
            Text("Summarized by \(summary.model.isEmpty ? "your model" : summary.model) from \(summary.entryCount) entr\(summary.entryCount == 1 ? "y" : "ies").")
                .font(Fonts.text(12)).foregroundStyle(palette.muted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette, radius: 12, border: palette.highlightLine)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Weekly summary, \(Summaries.weekLabel(start: summary.start, end: summary.end))")
    }
}
