import SwiftUI
import PhotosUI
import AVKit

/// The writing surface. It owns its fields and autosaves 0.8 s after the last change, when it disappears, and when the
/// app goes to the background. A new draft becomes an entry on its first meaningful edit (or when media is attached).
/// Under 320 characters an entry is short (shareable, can carry media); from 320 it is long and private.
struct EditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    let editing: Editing

    @State private var fields: EntryFields
    @State private var entryId: String?
    @State private var saved: EntryFields?
    @State private var status: Status
    @State private var preview = false
    @State private var shareFile: URL?
    @State private var confirmArchive = false
    @State private var limitHint = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var saveTask: Task<Void, Never>?
    @State private var showNotes = false
    @State private var locating = false

    enum Status { case empty, dirty, saved, error
        var text: String { switch self { case .empty: "Start typing — it saves itself"; case .dirty: "Editing…"; case .saved: "Saved"; case .error: "Not saved — retrying on next edit" } }
    }

    init(editing: Editing, entry: Entry?) {
        self.editing = editing
        _fields = State(initialValue: entry.map(EntryFields.init) ?? EntryFields(day: editing.day, prompt: editing.prompt))
        _entryId = State(initialValue: entry?.id)
        _saved = State(initialValue: entry.map(EntryFields.init))
        _status = State(initialValue: entry == nil ? .empty : .saved)
    }

    private var stored: Entry? { entryId.flatMap { id in model.entries.first { $0.id == id } } }
    private var media: [MediaItem] { stored?.media ?? [] }
    private var chars: Int { Domain.charCount(fields.body) }
    private var isToday: Bool { fields.day == model.today }
    private var isShort: Bool { Domain.fitsShort(fields.body) }
    private var tags: [String] { Domain.extractTags(fields.body) }

    private func changed() {
        status = .dirty
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(for: .milliseconds(800)); if !Task.isCancelled { flush() } }
    }

    @discardableResult
    private func flush(force: Bool = false) -> String? {
        saveTask?.cancel()
        let value = fields
        if let saved, saved == value { status = .saved; return entryId }
        if entryId == nil && !value.hasContent && !force { status = .empty; return nil }
        do {
            let entry = try model.save(value, id: entryId, editingKey: editing.key)
            entryId = entry.id
            saved = value
            status = .saved
        } catch { status = .error; model.fail(error) }
        return entryId
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                sheet
                if entryId != nil { navPanel }
            }
            .padding(sizeClass == .regular ? 24 : 16)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.canvas)
        .navigationTitle(isToday ? "Today" : Domain.formatDay(fields.day, weekday: false))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { fields.starred.toggle(); changed() } label: { Image(systemName: fields.starred ? "star.fill" : "star") }
                    .accessibilityLabel(fields.starred ? "Unstar entry" : "Star entry")
                Menu {
                    Button { flush(); if entryId != nil { showNotes = true } } label: { Label("View AI notes", systemImage: "sparkles") }.disabled(entryId == nil)
                    Button { exportMarkdown() } label: { Label("Export as Markdown", systemImage: "doc.text") }.disabled(!fields.hasContent)
                    Button(role: .destructive) { confirmArchive = true } label: { Label("Archive", systemImage: "archivebox") }.disabled(entryId == nil)
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More")
            }
            ToolbarItem(placement: .keyboard) { HStack { Spacer(); Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil); flush() } } }
        }
        .confirmationDialog("Archive this entry?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) { flush(); if let entryId { model.archive(entryId) } }
        } message: { Text("It leaves your list and stats. You can restore it from Archive.") }
        .sheet(item: $shareFile) { url in ShareSheet(items: [url]).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showNotes) { if let entryId { NotesView(entryId: entryId).environment(\.palette, palette).presentationDetents([.medium, .large]) } }
        .task { if entryId == nil && model.geotag { await locate(quiet: true) } }
        .onChange(of: picked) { _, items in if !items.isEmpty { Task { await attach(items) } } }
        .onDisappear { flush() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { flush() } }
    }

    // MARK: Sheet

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !media.isEmpty {
                // Media on top, like a post; swipe between items. Without media the sheet looks as before.
                MediaCarousel(media: media) { model.removeMedia($0) }
                    .padding(.horizontal, sizeClass == .regular ? -30 : -18)
                    .padding(.top, sizeClass == .regular ? -30 : -18)
                    .padding(.bottom, 4)
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(isToday ? "Today" : "Entry", color: palette.emphasis)
                    Text(Domain.formatDay(fields.day)).font(Fonts.serif(16)).italic().foregroundStyle(palette.muted)
                }
                Spacer()
                DatePicker("Date", selection: Binding(get: { Domain.localDate(fields.day) }, set: { fields.day = Domain.localDay($0); changed() }),
                           in: ...Date.distantFuture, displayedComponents: .date)
                    .labelsHidden()
                    .tint(palette.emphasis)
            }

            if let prompt = fields.prompt {
                HStack(alignment: .top) {
                    Text(prompt).font(Fonts.serif(17)).italic().foregroundStyle(palette.muted)
                    Spacer()
                    Button { fields.prompt = nil; changed() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Remove prompt")
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(palette.emphasis).frame(width: 3) }
            }

            Flow(spacing: 6) {
                ForEach(Mood.allCases) { mood in
                    let on = fields.mood == mood.rawValue
                    Button { fields.mood = on ? nil : mood.rawValue; changed() } label: {
                        HStack(spacing: 5) { Text(mood.glyph).saturation(on ? 1 : 0.15); Text(mood.label).font(Fonts.text(13, bold: on)) }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(on ? palette.emphasis : palette.muted)
                            .background(on ? palette.highlight : .clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? palette.highlightLine : palette.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mood: \(mood.label)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            whereBlock

            HStack {
                Picker("Mode", selection: $preview) { Text("Write").tag(false); Text("Preview").tag(true) }
                    .pickerStyle(.segmented).frame(maxWidth: 220)
                Spacer()
                kindBadge
            }

            if preview {
                Group { if fields.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Text("Nothing to preview yet.").foregroundStyle(palette.muted) } else { MarkdownText(text: fields.body) } }
                    .frame(maxWidth: .infinity, minHeight: HashtagTextView.minimumHeight, alignment: .topLeading)
            } else {
                HashtagTextView(text: Binding(get: { fields.body }, set: { fields.body = $0; limitHint = false; changed() }), palette: palette,
                                placeholder: isToday ? "How was today? Add #tags anywhere in the text." : "Write… add #tags anywhere.",
                                allows: { next in media.isEmpty || Domain.fitsShort(next) || Domain.charCount(next) <= chars },
                                onRejected: { limitHint = true }, onEndEditing: { flush() })
            }
            if limitHint {
                Text("With photos or a video attached, the entry stays under \(Domain.shortLimit) characters. Remove them to keep writing a long entry.")
                    .font(Fonts.text(13)).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.info, in: RoundedRectangle(cornerRadius: 6))
            }

            if isShort { mediaBlock }

            Divider().overlay(palette.line)
            HStack(alignment: .firstTextBaseline) {
                Text("\(Domain.wordCount(fields.body)) words · \(Domain.readingMinutes(Domain.wordCount(fields.body))) min read")
                Spacer()
                Text(status.text).foregroundStyle(status == .saved ? palette.accentInk : status == .error ? palette.danger : palette.muted)
            }
            .font(Fonts.mono(12))
            .foregroundStyle(palette.muted)
            if !tags.isEmpty {
                Flow(spacing: 6) { ForEach(tags, id: \.self) { Text("#\($0)").font(Fonts.text(12)).foregroundStyle(palette.accentInk) } }
                    .accessibilityLabel("Tags: \(tags.joined(separator: ", "))")
            }
        }
        .padding(sizeClass == .regular ? 30 : 18)
        .card(palette, radius: 12)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: palette.shadow, radius: 14, y: 6)
    }

    // MARK: Place and weather (geo-tag)

    private var whereBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(palette.muted)
                    TextField("Place", text: Binding(get: { fields.place ?? "" }, set: { fields.place = $0.isEmpty ? nil : String($0.prefix(Limits.place)); changed() }))
                        .font(Fonts.text(14)).textInputAutocapitalization(.words)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .overlay(Capsule().strokeBorder(palette.line))
                Button { Task { await locate(quiet: false) } } label: {
                    if locating { ProgressView() } else { Label(fields.latitude == nil ? "Locate" : "Update", systemImage: "location") }
                }
                .themedButton(small: true).disabled(locating)
            }
            if let latitude = fields.latitude, let longitude = fields.longitude {
                HStack(spacing: 8) {
                    Text(String(format: "%.3f, %.3f", latitude, longitude)).font(Fonts.mono(12)).foregroundStyle(palette.muted)
                    Button("Clear") { fields.latitude = nil; fields.longitude = nil; changed() }.font(Fonts.text(12)).foregroundStyle(palette.accentInk)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Weather.allCases) { weather in
                        let on = fields.weather == weather.rawValue
                        Button { fields.weather = on ? nil : weather.rawValue; changed() } label: {
                            Text(weather.glyph).saturation(on ? 1 : 0.15).frame(width: 34, height: 30)
                                .background(on ? palette.highlight : .clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(on ? palette.highlightLine : palette.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Weather: \(weather.label)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    TextField("—", text: Binding(get: { fields.temperature.map(String.init) ?? "" }, set: { value in
                        if value.isEmpty { fields.temperature = nil; changed() }
                        else if let number = Int(value), Weather.temperatureRange.contains(number) { fields.temperature = number; changed() }
                    }))
                    .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.center).font(Fonts.text(14))
                    .frame(width: 52).padding(.vertical, 5).overlay(Capsule().strokeBorder(palette.line))
                    .accessibilityLabel("Temperature in degrees Celsius")
                    Text("°C").font(Fonts.text(13)).foregroundStyle(palette.muted)
                }
            }
        }
    }

    /// Fills coordinates and, when the place is empty, a place name from Apple's reverse geocoder.
    private func locate(quiet: Bool) async {
        locating = true
        defer { locating = false }
        do {
            let tag = try await Location.shared.tag()
            fields.latitude = tag.latitude; fields.longitude = tag.longitude
            if (fields.place ?? "").isEmpty, let place = tag.place { fields.place = String(place.prefix(Limits.place)) }
            if entryId != nil || fields.hasContent { changed() }
        } catch { if !quiet { model.fail(error) } }
    }

    private var kindBadge: some View {
        Text(isShort ? "SHORT · \(chars)/\(Domain.shortLimit)" : "LONG · PRIVATE")
            .font(Fonts.mono(11, bold: true))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(isShort ? palette.emphasis : palette.muted)
            .background(isShort ? palette.highlight : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(isShort ? palette.highlightLine : palette.line))
            .accessibilityLabel(isShort ? "Short entry, \(chars) of \(Domain.shortLimit) characters. Can be shared." : "Long entry. Private, can’t be shared.")
    }

    private var mediaBlock: some View {
        let photos = media.filter { $0.type == "photo" }.count, hasVideo = media.contains { $0.type == "video" }
        let remaining = media.isEmpty ? Domain.maxPhotos : (hasVideo ? 0 : Domain.maxPhotos - photos)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                PhotosPicker(selection: $picked, maxSelectionCount: max(remaining, 1),
                             matching: media.isEmpty ? .any(of: [.images, .videos]) : .images, preferredItemEncoding: .compatible) {
                    Label(importing ? "Adding…" : media.isEmpty ? "Add photos or a video" : "Add photo", systemImage: "photo.on.rectangle")
                }
                .themedButton(small: true)
                .disabled(remaining == 0 || importing)
                Text("Up to \(Domain.maxPhotos) photos, or one video of up to 2 minutes.").font(Fonts.text(12)).foregroundStyle(palette.muted)
            }
        }
        .padding(.top, 6)
    }

    /// Photos become JPEG and videos H.264 MP4; checks (count, video length, short entry) run in the store.
    private func attach(_ items: [PhotosPickerItem]) async {
        importing = true
        defer { importing = false; picked = [] }
        let videos = items.filter { $0.supportedContentTypes.contains { $0.conforms(to: .movie) } }
        if !videos.isEmpty && (items.count > 1 || !media.isEmpty) { model.notify("Add one video on its own, or up to three photos.", error: true); return }
        guard let id = flush(force: true) else { return }
        do {
            for item in items {
                if videos.contains(item) {
                    guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw AppError(400, "That video could not be read.") }
                    defer { try? FileManager.default.removeItem(at: movie.url) }
                    try model.addMedia(id, data: try await MediaPreparer.video(at: movie.url))
                } else {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError(400, "That photo could not be read.") }
                    try model.addMedia(id, data: try MediaPreparer.photo(data))
                }
            }
        } catch { model.fail(error) }
    }

    // MARK: Entry navigation

    private var navPanel: some View {
        let live = model.live
        let index = entryId.flatMap { id in live.firstIndex { $0.id == id } }
        let newer = index.flatMap { $0 > 0 ? live[$0 - 1] : nil }
        let older = index.flatMap { $0 + 1 < live.count ? live[$0 + 1] : nil }
        return HStack {
            Button { flush(); if let newer { model.replaceOpen(newer) } } label: { Label("Newer", systemImage: "chevron.left") }.themedButton(small: true).disabled(newer == nil)
            Spacer()
            Button { flush(); if let older { model.replaceOpen(older) } } label: { HStack { Text("Older"); Image(systemName: "chevron.right") } }.themedButton(small: true).disabled(older == nil)
        }
        .padding(16)
        .card(palette, radius: 10)
    }

    private func exportMarkdown() {
        flush()
        let entry = Entry(id: entryId ?? "draft", journalId: model.journalId, day: fields.day, body: fields.body, mood: fields.mood,
                          tags: tags, starred: fields.starred, archived: false, prompt: fields.prompt, place: fields.place, latitude: fields.latitude,
                          longitude: fields.longitude, weather: fields.weather, temperature: fields.temperature, createdAt: "", updatedAt: "")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Domain.fileName(entry))
        do { try Domain.markdown(entry, journalTitle: model.journal?.title ?? "").write(to: url, atomically: true, encoding: .utf8); shareFile = url }
        catch { model.fail(error) }
    }
}

/// A picked video, copied out of the picker's temporary location.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in SentTransferredFile(movie.url) } importing: { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// A stored photo (scaled to fit) or a playable video.
struct MediaThumb: View {
    @Environment(\.palette) private var palette
    let url: URL
    let item: MediaItem
    var large = false
    var body: some View {
        Group {
            if item.type == "photo", let image = UIImage(contentsOfFile: url.path) {
                if large {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 420)
                } else {
                    Color.clear.aspectRatio(1, contentMode: .fit).overlay(Image(uiImage: image).resizable().scaledToFill()).clipped()
                }
            } else if item.type == "video" {
                VideoPlayer(player: AVPlayer(url: url)).frame(height: large ? 320 : 160)
            } else {
                palette.surface.aspectRatio(1, contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.line))
        .accessibilityLabel(item.type == "photo" ? "Photo" : "Video, \(Int((item.duration ?? 0).rounded())) seconds")
    }
}
