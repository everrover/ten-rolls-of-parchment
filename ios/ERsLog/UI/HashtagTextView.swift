import SwiftUI
import UIKit

/// The entry text editor: a self-sizing UITextView that highlights inline #hashtags as you type (same pattern as the web),
/// keeps the system Look Up / Translate menu, and can refuse edits (used to keep entries with media under 320 characters).
struct HashtagTextView: UIViewRepresentable {
    @Binding var text: String
    var palette: Palette
    var placeholder: String
    /// Return false to reject an edit; `onRejected` then runs.
    var allows: (String) -> Bool = { _ in true }
    var onRejected: () -> Void = {}
    var onEndEditing: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.accessibilityLabel = "Entry text (Markdown, #tags inline)"
        let label = UILabel()
        label.numberOfLines = 0
        label.tag = 99
        view.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([label.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
                                     label.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                                     label.widthAnchor.constraint(equalTo: view.widthAnchor)])
        context.coordinator.apply(text, to: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text || context.coordinator.lastPalette != palette { context.coordinator.apply(text, to: view) }
    }

    /// About four lines of text (18 pt serif, 6 pt line spacing, plus insets); the view grows with its text.
    static var minimumHeight: CGFloat { 4 * (Fonts.serifUIFont(18).lineHeight + 6) + 16 }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitted.height, HashtagTextView.minimumHeight))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: HashtagTextView
        var lastPalette: Palette?
        init(_ parent: HashtagTextView) { self.parent = parent }

        private var lineStyle: NSParagraphStyle { let style = NSMutableParagraphStyle(); style.lineSpacing = 6; return style }

        /// Re-styles the whole text: serif body, accent-tinted highlight behind each #hashtag. Keeps the selection.
        func apply(_ text: String, to view: UITextView) {
            let palette = parent.palette
            lastPalette = palette
            let font = Fonts.serifUIFont(18)
            let attributed = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor(palette.ink), .paragraphStyle: lineStyle])
            for range in Domain.hashtagRanges(text) {
                attributed.addAttributes([.backgroundColor: UIColor(palette.highlight), .foregroundColor: UIColor(palette.accentInk)], range: range)
            }
            let selection = view.selectedRange
            view.attributedText = attributed
            view.typingAttributes = [.font: font, .foregroundColor: UIColor(palette.ink), .paragraphStyle: lineStyle]
            view.tintColor = UIColor(palette.emphasis)
            if selection.location + selection.length <= (text as NSString).length { view.selectedRange = selection }
            if let label = view.viewWithTag(99) as? UILabel {
                label.text = parent.placeholder
                label.font = font
                label.textColor = UIColor(palette.subtle)
                label.isHidden = !text.isEmpty
            }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            let next = (textView.text as NSString).replacingCharacters(in: range, with: replacement)
            if parent.allows(next) { return true }
            parent.onRejected()
            return false
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            // Don't restyle while the keyboard is composing (e.g. Japanese input), it would break the marked text.
            if textView.markedTextRange == nil { apply(textView.text, to: textView) }
            textView.invalidateIntrinsicContentSize()
        }

        func textViewDidEndEditing(_ textView: UITextView) { parent.onEndEditing() }
    }
}
