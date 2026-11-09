import Foundation
#if os(macOS)
import AppKit
#endif

/// Plain `"` and `'` in Markdown, never typographic quotes: they are what
/// Markdown, YAML frontmatter and code expect, and they search as typed.
public enum StraightQuotes {
    /// Replaces “ ” „ ‟ with " and ‘ ’ ‚ ‛ with '. Each replacement keeps
    /// the text's length, so a caret position stays valid.
    public static func normalize(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { curly.contains($0) }) else { return text }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            scalars.append(doubles.contains(scalar) ? "\"" : singles.contains(scalar) ? "'" : scalar)
        }
        return String(scalars)
    }

    private static let doubles: Set<Unicode.Scalar> = ["\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}"]
    private static let singles: Set<Unicode.Scalar> = ["\u{2018}", "\u{2019}", "\u{201A}", "\u{201B}"]
    private static let curly = doubles.union(singles)
}

#if os(macOS)
/// Keeps the editor from turning typed quotes into typographic ones. The
/// engine turns quote substitution back on whenever the caret moves or the
/// text is restyled, so it is switched off again right after each change,
/// before the next keystroke.
@MainActor
final class StraightQuotesController {
    private weak var textView: NSTextView?

    func attach(to textView: NSTextView?) {
        NotificationCenter.default.removeObserver(self)
        self.textView = textView
        guard let textView else { return }
        for name in [NSTextView.didChangeSelectionNotification, NSText.didChangeNotification,
                     NSText.didBeginEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(reset), name: name, object: textView)
        }
        reset()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func reset() {
        textView?.isAutomaticQuoteSubstitutionEnabled = false
        DispatchQueue.main.async { [weak self] in self?.textView?.isAutomaticQuoteSubstitutionEnabled = false }
    }
}
#endif
