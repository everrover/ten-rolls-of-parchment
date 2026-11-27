import SwiftUI
import UIKit

/// Tapping anywhere outside a text field or text view puts the keyboard away.
///
/// One tap recognizer is installed on the window (so it also covers sheets presented in it). It never cancels touches, so buttons,
/// pickers and links still get the same tap, and touches that land inside a text input are ignored, so moving from one field to
/// another keeps the keyboard up.
final class KeyboardDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismisser()
    static let recognizerName = "erslog.keyboard-dismiss"

    func install(on window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0.name == Self.recognizerName }) else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismiss(_:)))
        tap.name = Self.recognizerName
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
    }

    @objc private func dismiss(_ recognizer: UITapGestureRecognizer) { recognizer.view?.endEditing(true) }

    /// Whether a touch on this view should dismiss the keyboard: not when it is inside a text field or text view.
    static func dismisses(touchOn view: UIView?) -> Bool {
        var current = view
        while let candidate = current {
            if candidate is UITextField || candidate is UITextView { return false }
            current = candidate.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        Self.dismisses(touchOn: touch.view)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Place once in a root view (`.background(KeyboardDismissOnTap())`) to install `KeyboardDismisser` on its window.
struct KeyboardDismissOnTap: UIViewRepresentable {
    final class Anchor: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { KeyboardDismisser.shared.install(on: window) }
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: Anchor, context: Context) {}
}
