import SwiftUI
import UIKit

/// Share a short entry on Instagram or X. The model drafts a post from the platform's prompt in Settings › Sharing; the
/// draft stays editable. Nothing is posted automatically: the iOS share sheet (with the photos/video) or X's composer opens.
struct ShareView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let entry: Entry
    @State private var platform: SharePlatform = .instagram
    @State private var drafts: [SharePlatform: String] = [:]
    @State private var drafting: SharePlatform?
    @State private var usedModel: [SharePlatform: String] = [:]
    @State private var error: String?
    @State private var sheetItems: ShareItems?

    struct ShareItems: Identifiable { let id = UUID(); let items: [Any] }

    private var text: Binding<String> { Binding(get: { drafts[platform] ?? "" }, set: { drafts[platform] = $0 }) }
    private var count: Int { Domain.charCount(drafts[platform] ?? "") }
    private var mediaURLs: [URL] { entry.media.map { model.mediaURL($0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Platform", selection: $platform) { ForEach(SharePlatform.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                    HStack {
                        Button { Task { await draft() } } label: { Label(drafting == platform ? "Drafting…" : (drafts[platform]?.isEmpty == false ? "Draft again" : "Draft with AI"), systemImage: "sparkles") }
                            .buttonStyle(.borderedProminent).disabled(drafting != nil)
                        Button("Use my words") { drafts[platform] = entry.body.trimmingCharacters(in: .whitespacesAndNewlines) }.buttonStyle(.bordered)
                    }
                    if let error { Text(error).font(Fonts.text(13)).foregroundStyle(palette.danger) }
                }
                Section {
                    TextEditor(text: text).font(Fonts.serif(16)).frame(minHeight: 160)
                } header: {
                    Text(platform == .twitter ? "Post" : "Caption") + Text(usedModel[platform].map { " · drafted by \($0)" } ?? "")
                } footer: {
                    Text("\(count) / \(platform.limit) characters" + (count > platform.limit ? " — \(platform.label) won’t accept this, shorten it." : ""))
                        .foregroundStyle(count > platform.limit ? palette.danger : palette.muted)
                }
                if !entry.media.isEmpty {
                    Section("Media") {
                        ScrollView(.horizontal) {
                            HStack { ForEach(entry.media) { MediaThumb(url: model.mediaURL($0), item: $0).frame(width: 90) } }
                        }
                    }
                }
                Section {
                    if platform == .instagram {
                        if entry.media.isEmpty { Text("Instagram posts need a photo or video. Add one to this entry first.").font(Fonts.text(13)).foregroundStyle(palette.muted) }
                        Button { share(copyCaption: true) } label: { Label("Share to Instagram…", systemImage: "square.and.arrow.up") }
                            .disabled(entry.media.isEmpty || (drafts[platform] ?? "").isEmpty)
                        Button { copy() } label: { Label("Copy caption", systemImage: "doc.on.doc") }.disabled((drafts[platform] ?? "").isEmpty)
                    } else {
                        Button { openX() } label: { Label("Post on X", systemImage: "arrow.up.right.square") }
                            .disabled((drafts[platform] ?? "").isEmpty || count > platform.limit)
                        if !entry.media.isEmpty {
                            Button { share(copyCaption: false) } label: { Label("Share with media…", systemImage: "square.and.arrow.up") }
                                .disabled((drafts[platform] ?? "").isEmpty || count > platform.limit)
                        }
                    }
                } footer: {
                    Text(platform == .instagram
                         ? "Opens the share sheet with your photos or video; choose Instagram. The caption is copied first — paste it in Instagram."
                         : "Post on X opens X’s composer with the text. Share with media opens the share sheet with the text and your photos or video; choose X.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.canvas)
            .navigationTitle("Share this entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $sheetItems) { ShareSheet(items: $0.items).presentationDetents([.medium, .large]) }
        }
        .tint(palette.emphasis)
    }

    private func draft() async {
        drafting = platform; error = nil
        let target = platform
        defer { drafting = nil }
        do {
            let result = try await Share.draft(entry, platform: target, settings: model.settings)
            drafts[target] = result.text
            usedModel[target] = result.model
        } catch { self.error = (error as? AppError)?.message ?? error.localizedDescription }
    }

    private func copy() {
        UIPasteboard.general.string = drafts[platform] ?? ""
        model.notify("Caption copied.")
    }

    private func share(copyCaption: Bool) {
        let caption = drafts[platform] ?? ""
        if copyCaption { UIPasteboard.general.string = caption }
        // Instagram ignores shared text, so its caption goes on the clipboard; X takes the text with the media.
        sheetItems = ShareItems(items: (copyCaption ? [] : [caption]) + mediaURLs.map { $0 as Any })
    }

    private func openX() {
        if let url = Share.intentURL(drafts[platform] ?? "") { UIApplication.shared.open(url) }
    }
}
