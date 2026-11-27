import SwiftUI

/// AI notes for one entry: a short summary, topic tags, and a description of each photo or video, made by your model.
/// Ask AI and the daily/weekly summaries use them. Opened from the editor's menu, next to Export and Archive.
struct NotesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let entryId: String
    @State private var note: EntryNote?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let note {
                        if model.isStale(note, entryId: entryId) {
                            Text("The entry has changed since these notes were made.").font(Fonts.text(13)).padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading).background(palette.info, in: RoundedRectangle(cornerRadius: 6))
                        }
                        Eyebrow("Summary")
                        Text(note.summary.isEmpty ? "—" : note.summary).font(Fonts.serif(17))
                        if !note.tags.isEmpty {
                            Eyebrow("Tags")
                            Flow(spacing: 6) { ForEach(note.tags, id: \.self) { Text("#\($0)").font(Fonts.text(13)).foregroundStyle(palette.accentInk) } }
                        }
                        if !note.media.isEmpty {
                            Eyebrow("Photos and video")
                            ForEach(Array(note.media.enumerated()), id: \.offset) { index, item in
                                Text("\(index + 1). \(item.text)").font(Fonts.text(14)).foregroundStyle(item.described ? palette.ink : palette.muted)
                            }
                        }
                        Text("Made by \(note.model.isEmpty ? "your model" : note.model) on \(Self.date(note.createdAt)). Ask AI and the daily and weekly summaries use these notes.")
                            .font(Fonts.text(12)).foregroundStyle(palette.muted)
                    } else {
                        Text(model.canSummarize
                             ? (model.settings.autoSummaries ? "No AI notes yet. They are made automatically for entries from the last 14 days; you can make them now." : "No AI notes yet. Make them now, or turn on automatic summaries in Settings.")
                             : "Connect a model in Settings › Local AI connection (or turn on Apple Intelligence) to make AI notes.")
                            .font(Fonts.text(15)).foregroundStyle(palette.muted)
                    }
                    if let error { Text(error).font(Fonts.text(14)).foregroundStyle(palette.danger) }
                    Button { Task { await make() } } label: {
                        HStack { if busy { ProgressView() }; Text(busy ? "Making notes…" : note == nil ? "Make notes" : "Remake notes") }
                    }
                    .themedButton(.primary).disabled(busy || !model.canSummarize)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(palette.canvas)
            .navigationTitle("AI notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { note = model.note(entryId) }
        }
    }

    private func make() async {
        busy = true; error = nil
        defer { busy = false }
        do { note = try await model.makeNote(entryId) } catch { self.error = (error as? AppError)?.message ?? error.localizedDescription }
    }

    static func date(_ iso: String) -> String {
        guard let normalized = Clock.normalized(iso), let date = ISO8601DateFormatter.full.date(from: normalized) else { return iso }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

extension ISO8601DateFormatter {
    static let full: ISO8601DateFormatter = { let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return formatter }()
}
