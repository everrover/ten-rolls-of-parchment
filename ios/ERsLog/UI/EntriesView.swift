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
    private var groups: [(String, [Entry])] {
        var result: [(String, [Entry])] = []
        for entry in filtered.prefix(shown) {
            let key = Domain.monthKey(entry.day)
            if result.last?.0 == key { result[result.count - 1].1.append(entry) } else { result.append((key, [entry])) }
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
                ForEach(groups, id: \.0) { key, entries in
                    Eyebrow(Domain.formatMonth(key)).padding(.top, 8)
                    ForEach(entries) { entry in
                        PostCard(entry: entry)
                            // The post's bottom edge in the feed's coordinate space.
                            .background(GeometryReader { proxy in Color.clear.preference(key: PostOffsets.self, value: [entry.id: proxy.frame(in: .named("feed")).maxY - 90]) })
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
