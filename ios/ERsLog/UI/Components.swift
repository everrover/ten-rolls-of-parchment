import SwiftUI
import UIKit

struct Eyebrow: View {
    @Environment(\.palette) private var palette
    let text: String
    var color: Color?
    init(_ text: String, color: Color? = nil) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(Fonts.mono(11, bold: true)).tracking(1.2).foregroundStyle(color ?? palette.muted)
    }
}

struct Chip: View {
    @Environment(\.palette) private var palette
    let text: String
    var on = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(Fonts.text(13)).padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(on ? palette.emphasis : palette.ink)
                .background(on ? palette.highlight : palette.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? palette.highlightLine : palette.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Wrapping row layout for chips and moods.
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += line + spacing; x = 0; line = 0 }
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; line = max(line, size.height)
        }
    }
}

struct ToastView: View {
    @Environment(\.palette) private var palette
    let toast: AppModel.Toast
    var dismiss: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Text(toast.message).font(Fonts.text(14)).frame(maxWidth: .infinity, alignment: .leading)
            Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Dismiss")
        }
        .foregroundStyle(toast.error ? palette.danger : palette.canvas)
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
        .background(toast.error ? palette.dangerBg : palette.ink, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(toast.error ? palette.dangerLine : .clear))
        .shadow(color: palette.shadow, radius: 12, y: 6)
        .padding(.horizontal, 16)
        .frame(maxWidth: 560)
        .accessibilityAddTraits(.isStaticText)
        .task(id: toast.id) {
            try? await Task.sleep(for: .seconds(toast.error ? 7 : 3.5))
            dismiss()
        }
    }
}

/// UIActivityViewController for exports.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension String: @retroactive Identifiable { public var id: String { self } }
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
