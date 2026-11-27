import SwiftUI

/// Stats tab: entries, words, streak and today, then the streak card (last 7 days; expand for month and year views).
struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let stats = model.stats, goal = model.settings.dailyGoal
        let met = goal > 0 ? stats.todayWords >= goal : stats.todayWords > 0
        ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 4 : 2), spacing: 12) {
                    tile("Entries", "\(stats.entries)")
                    tile("Words", stats.words.formatted())
                    tile("Streak", "\(stats.streak)", note: "best \(stats.longest)", flame: true)
                    tile("Today", met ? "✅" : "❌", note: goal > 0 ? "\(stats.todayWords) / \(goal) words" : "\(stats.todayWords) words")
                }
                StreakCard()
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas)
        .navigationTitle("Stats")
    }

    private func tile(_ label: String, _ value: String, note: String? = nil, flame: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(label)
            HStack(spacing: 4) {
                if flame { Image(systemName: "flame.fill").font(.system(size: 18)).foregroundStyle(palette.emphasis) }
                Text(value).font(Fonts.serif(26, bold: true)).foregroundStyle(palette.emphasis)
            }
            if let note { Text(note).font(Fonts.text(12)).foregroundStyle(palette.muted) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .card(palette, radius: 10)
        .accessibilityElement(children: .combine)
    }
}

struct StreakCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var expanded = false
    @State private var range = Range.week
    @State private var month = Domain.localDay()

    enum Range: String, CaseIterable, Identifiable { case week = "Week", month = "Month", year = "Year"; var id: String { rawValue } }

    private func color(_ day: String) -> Color { palette.level(Domain.level(words: model.stats.days[day] ?? 0, goal: model.settings.dailyGoal)) }
    private func label(_ day: String) -> String { "\(Domain.formatDay(day)): \(model.stats.days[day] ?? 0) words" }
    private func open(_ day: String) { model.dayFilter = day; model.tab = .entries; model.path = [] }

    var body: some View {
        let stats = model.stats
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "flame.fill").foregroundStyle(palette.emphasis)
                Text("\(stats.streak) day\(stats.streak == 1 ? "" : "s") in a row").font(Fonts.serif(18, bold: true)).foregroundStyle(palette.emphasis)
                Text("· best \(stats.longest)").font(Fonts.text(14)).foregroundStyle(palette.muted)
                Spacer()
                Button { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } } label: {
                    Label(expanded ? "Collapse" : "Expand", systemImage: expanded ? "chevron.up" : "chevron.down")
                }
                .themedButton(small: true)
            }
            if expanded {
                Picker("Range", selection: $range) { ForEach(Range.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(maxWidth: 320)
            }
            switch expanded ? range : .week {
            case .week: week
            case .month: monthView
            case .year: year
            }
            Text("Stronger colour means closer to your daily goal. Tap a day to see its entries.").font(Fonts.text(12)).foregroundStyle(palette.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette, radius: 12)
    }

    private var week: some View {
        HStack(spacing: 8) {
            ForEach(Domain.lastDays(model.today), id: \.self) { day in
                Button { open(day) } label: {
                    VStack(spacing: 6) {
                        Text(Domain.weekdayShort(day).uppercased()).font(Fonts.mono(10, bold: true)).foregroundStyle(day == model.today ? palette.emphasis : palette.muted)
                        RoundedRectangle(cornerRadius: 8).fill(color(day)).aspectRatio(1, contentMode: .fit)
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(day == model.today ? palette.ink : .clear, lineWidth: 2))
                        Text("\(model.stats.days[day] ?? 0)").font(Fonts.mono(11)).foregroundStyle(palette.muted)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 60)
                .accessibilityLabel(label(day))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var monthView: some View {
        let weeks = Domain.monthWeeks(month)
        return VStack(spacing: 8) {
            HStack {
                Button { month = Domain.addMonths(month, -1) } label: { Image(systemName: "chevron.left") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Previous month")
                Spacer()
                Text(Domain.formatMonth(String(month.prefix(7)))).font(Fonts.text(15, bold: true))
                Spacer()
                Button { month = Domain.addMonths(month, 1) } label: { Image(systemName: "chevron.right") }.buttonStyle(IconButtonStyle())
                    .disabled(month.prefix(7) >= model.today.prefix(7)).accessibilityLabel("Next month")
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow { ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { index in Text(["M", "T", "W", "T", "F", "S", "S"][index]).font(Fonts.mono(11, bold: true)).foregroundStyle(palette.muted) } }
                ForEach(weeks.indices, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            if let day = weeks[row][column] {
                                Button { open(day) } label: {
                                    Text(String(Int(day.suffix(2)) ?? 0)).font(Fonts.mono(12)).frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                                        .foregroundStyle(palette.ink)
                                        .background(color(day), in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(day == model.today ? palette.ink : .clear, lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                                .disabled(day > model.today)
                                .opacity(day > model.today ? 0.35 : 1)
                                .accessibilityLabel(label(day))
                            } else { Color.clear.aspectRatio(1, contentMode: .fit) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 440)
    }

    private var year: some View {
        let weeks = Domain.heatmapWeeks(today: model.today)
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                        VStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { row in
                                if let day = week[row] {
                                    RoundedRectangle(cornerRadius: 2).fill(color(day)).frame(width: 12, height: 12)
                                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(day == model.today ? palette.ink : .clear, lineWidth: 1))
                                        .onTapGesture { open(day) }
                                        .accessibilityLabel(label(day)).accessibilityAddTraits(.isButton)
                                } else { Color.clear.frame(width: 12, height: 12) }
                            }
                        }
                        .id(index)
                    }
                }
            }
            .onAppear { reader.scrollTo(weeks.count - 1, anchor: .trailing) }
        }
    }
}
