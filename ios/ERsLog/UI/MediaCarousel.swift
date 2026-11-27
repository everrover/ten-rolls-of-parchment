import SwiftUI
import AVKit

/// Instagram-style media: a square, swipe left/right between photos and the video, with page dots and an "n/m" badge.
/// Paging is horizontal only, so vertical scrolling of the feed is never blocked.
struct MediaCarousel: View {
    @EnvironmentObject private var model: AppModel
    let media: [MediaItem]
    var onRemove: ((MediaItem) -> Void)?
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(media.enumerated()), id: \.element.id) { index, item in
                slide(item).tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .always : .never))
        .indexViewStyle(.page(backgroundDisplayMode: .interactive))
        .aspectRatio(1, contentMode: .fit)
        .background(Color.black)
        .overlay(alignment: .topTrailing) {
            if media.count > 1 {
                Text("\(page + 1)/\(media.count)").font(Fonts.mono(12, bold: true)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule()).padding(10)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Post media, \(media.count) item\(media.count == 1 ? "" : "s")")
        .onChange(of: media.count) { _, count in page = min(page, max(0, count - 1)) }
    }

    @ViewBuilder private func slide(_ item: MediaItem) -> some View {
        let url = model.mediaURL(item)
        ZStack(alignment: .topLeading) {
            if item.type == "photo", let image = UIImage(contentsOfFile: url.path) {
                Color.clear.overlay(Image(uiImage: image).resizable().scaledToFill()).clipped()
                    .accessibilityLabel("Photo")
            } else if item.type == "video" {
                VideoPlayer(player: AVPlayer(url: url))
                    .accessibilityLabel("Video, \(Int((item.duration ?? 0).rounded())) seconds")
            } else {
                Color.gray
            }
            if let onRemove {
                Button { onRemove(item) } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(.black.opacity(0.6), in: Circle())
                }
                .padding(10)
                .accessibilityLabel(item.type == "photo" ? "Remove photo" : "Remove video")
            }
        }
    }
}

/// One post in the feed: header, media (if any), then the caption (about 320 characters; "more" shows the rest).
struct PostCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    let entry: Entry
    var journalTitle: String?
    var actions: AnyView?
    @State private var expanded = false
    @State private var sharing = false

    private var canShare: Bool { !entry.archived && entry.kind == .short && !entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let short = Domain.caption(entry.body)
        let text = expanded ? Domain.caption(entry.body, limit: .max).text : short.text
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Domain.dayOfMonth(entry.day)).font(Fonts.serif(22, bold: true)).foregroundStyle(palette.emphasis)
                Text(Domain.formatDay(entry.day, year: false)).font(Fonts.mono(12)).foregroundStyle(palette.muted)
                if let mood = Mood(rawValue: entry.mood ?? 0) { Text(mood.glyph).accessibilityLabel("Mood: \(mood.label)") }
                if let journalTitle { Text(journalTitle).font(Fonts.text(12)).foregroundStyle(palette.muted).padding(.horizontal, 6).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.line)) }
                Spacer()
                if let actions { actions } else {
                    if canShare {
                        Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(IconButtonStyle()).accessibilityLabel("Share on Instagram or X")
                    }
                    Button { model.toggleStar(entry) } label: { Image(systemName: entry.starred ? "star.fill" : "star") }
                        .buttonStyle(IconButtonStyle(active: entry.starred)).accessibilityLabel(entry.starred ? "Unstar" : "Star")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture { if !entry.archived { model.open(entry) } }

            let place = Domain.placeLine(entry)
            if !place.isEmpty {
                Label(place, systemImage: "mappin.and.ellipse").font(Fonts.text(13)).foregroundStyle(palette.muted)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }

            if !entry.media.isEmpty { MediaCarousel(media: entry.media) }

            VStack(alignment: .leading, spacing: 6) {
                if let prompt = entry.prompt { Text(prompt).font(Fonts.serif(13)).italic().foregroundStyle(palette.muted) }
                if text.isEmpty {
                    Text("No caption.").font(Fonts.serif(16)).foregroundStyle(palette.muted)
                } else {
                    (tagged(text) + Text(short.more && !expanded ? "… " : "").foregroundColor(palette.ink))
                        .font(Fonts.serif(16)).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { if !entry.archived { model.open(entry) } }
                    if short.more {
                        Button(expanded ? "less" : "more") { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } }
                            .font(Fonts.text(14)).foregroundStyle(palette.muted)
                    }
                }
            }
            .padding(14)
        }
        .card(palette, radius: 12)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $sharing) { ShareView(entry: entry).environmentObject(model).environment(\.palette, palette) }
    }

    /// Caption with inline #tags in the accent colour.
    private func tagged(_ text: String) -> Text {
        let ns = text as NSString
        var result = Text(""), last = 0
        for range in Domain.hashtagRanges(text) {
            if range.location > last { result = result + Text(ns.substring(with: NSRange(location: last, length: range.location - last))).foregroundColor(palette.ink) }
            result = result + Text(ns.substring(with: range)).foregroundColor(palette.accentInk)
            last = range.location + range.length
        }
        if last < ns.length { result = result + Text(ns.substring(from: last)).foregroundColor(palette.ink) }
        return result
    }
}
