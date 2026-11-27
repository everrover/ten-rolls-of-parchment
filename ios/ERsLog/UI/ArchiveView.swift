import SwiftUI

/// Archived entries: this journal or all journals. Only archived entries can be deleted permanently, and that asks first.
struct ArchiveView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var allJournals = false
    @State private var list: [Entry] = []
    @State private var confirm: Entry?

    private func refresh() { list = model.archivedEntries() }
    private var shown: [Entry] { list.filter { allJournals || $0.journalId == model.journalId } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Archived entries leave your list and stats. Restore them any time.").font(Fonts.text(14)).foregroundStyle(palette.muted)
                Picker("Scope", selection: $allJournals) { Text("This journal").tag(false); Text("All journals").tag(true) }.pickerStyle(.segmented).frame(maxWidth: 360)
                if shown.isEmpty {
                    Text("Nothing archived\(allJournals ? "" : " in this journal").").font(Fonts.serif(17)).frame(maxWidth: .infinity).padding(40)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
                LazyVStack(spacing: 14) {
                    ForEach(shown) { entry in
                        PostCard(entry: entry, journalTitle: allJournals ? model.journals.first { $0.id == entry.journalId }?.title : nil, actions: AnyView(HStack(spacing: 6) {
                            Button { model.restore(entry); refresh() } label: { Label("Restore", systemImage: "arrow.uturn.backward") }.themedButton(small: true)
                            Button { confirm = entry } label: { Label("Delete", systemImage: "trash") }.themedButton(.danger, small: true)
                        }))
                    }
                }
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas)
        .navigationTitle("Archive")
        .onAppear(perform: refresh)
        .onChange(of: model.entries) { _, _ in refresh() }
        .confirmationDialog("Delete permanently?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { entry in
            Button("Delete forever", role: .destructive) { model.deletePermanently(entry); refresh() }
        } message: { entry in
            Text("The entry from \(Domain.formatDay(entry.day))\(entry.media.isEmpty ? "" : ", with its photos or video,") will be removed from this device. This cannot be undone, unless you have it in a backup ZIP.")
        }
    }
}
