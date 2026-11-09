#if os(iOS)
import SwiftUI
import UIKit

/// The iOS Markdown editor, for SwiftUI. Edits Markdown source in place
/// (the binding always holds the exact text), with Andesite's syntax
/// highlighted: headings, emphasis, lists and checklists, quotes, code,
/// `[[wiki links]]`, `![[embeds]]`, `#tags`, `^block-ids` and frontmatter.
///
///     AndesiteTextEditor(text: $markdown, onOpenLink: { target in … })
///
/// The binding is updated as the user types, except while an input method
/// is composing (Korean jamo, say): the composed text arrives once it is
/// committed, so nothing outside ever sees or rewrites half a syllable.
public struct AndesiteTextEditor: UIViewRepresentable {
    @Binding var text: String
    var fontName: String
    var fontSize: CGFloat
    var codeFontName: String
    var tint: UIColor
    var isEditable: Bool
    var navigator: MarkdownEditorNavigator?
    var onOpenLink: ((MarkdownLinkTarget) -> Void)?

    public init(text: Binding<String>, fontName: String = "", fontSize: CGFloat = 17,
                codeFontName: String = "", tint: UIColor = .tintColor, isEditable: Bool = true,
                navigator: MarkdownEditorNavigator? = nil,
                onOpenLink: ((MarkdownLinkTarget) -> Void)? = nil) {
        _text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.codeFontName = codeFontName
        self.tint = tint
        self.isEditable = isEditable
        self.navigator = navigator
        self.onOpenLink = onOpenLink
    }

    private var style: MarkdownStyle {
        MarkdownStyle(fontName: fontName, fontSize: fontSize, codeFontName: codeFontName, tint: tint)
    }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIView(context: Context) -> UITextView {
        let view = MarkdownTextView(style: style)
        view.delegate = context.coordinator
        view.text = text
        view.restyleAll()
        view.isEditable = isEditable
        view.accessibilityLabel = "Note text"
        view.onTextChange = { [weak coordinator = context.coordinator] text in coordinator?.push(text) }
        navigator?.attach(to: view)
        context.coordinator.lastText = text
        return view
    }

    public func updateUIView(_ uiView: UITextView, context: Context) {
        guard let view = uiView as? MarkdownTextView else { return }
        context.coordinator.parent = self
        view.onOpenLink = onOpenLink
        view.style = style
        if view.isEditable != isEditable { view.isEditable = isEditable }
        navigator?.attach(to: view)
        // Changed from outside (a reload, a property edit): apply it, unless
        // the user is mid-composition, which would break the syllable.
        if text != context.coordinator.lastText, view.markedTextRange == nil, text != view.text {
            context.coordinator.isApplyingBinding = true
            view.setMarkdown(text)
            context.coordinator.isApplyingBinding = false
            context.coordinator.lastText = text
        }
    }

    public static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        // Commit a composition in progress so it isn't lost.
        if uiView.markedTextRange != nil { uiView.unmarkText() }
    }

    @MainActor
    public final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AndesiteTextEditor
        /// The text last sent to (or received from) the binding.
        var lastText = ""
        var isApplyingBinding = false

        init(_ parent: AndesiteTextEditor) { self.parent = parent }

        func push(_ text: String) {
            guard !isApplyingBinding, text != lastText else { return }
            lastText = text
            parent.text = text
        }

        public func textViewDidChange(_ textView: UITextView) {
            (textView as? MarkdownTextView)?.textDidChange()
        }

        public func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Return in a list continues it (or ends it on an empty item).
            guard text == "\n", range.length == 0, textView.markedTextRange == nil,
                  let view = textView as? MarkdownTextView,
                  let edit = MarkdownFormatting.continuation(in: view.text ?? "", at: range.location) else { return true }
            view.perform(edit)
            return false
        }

        public func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.navigator?.scrolled()
        }

        public func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard let view = textView as? MarkdownTextView else { return nil }
            let format = UIMenu(title: "Format", image: UIImage(systemName: "textformat"), children: [
                UIAction(title: "Bold", image: UIImage(systemName: "bold")) { _ in view.apply(.bold) },
                UIAction(title: "Italic", image: UIImage(systemName: "italic")) { _ in view.apply(.italic) },
                UIAction(title: "Strikethrough", image: UIImage(systemName: "strikethrough")) { _ in view.apply(.strikethrough) },
                UIAction(title: "Highlight", image: UIImage(systemName: "highlighter")) { _ in view.apply(.highlight) },
                UIAction(title: "Code", image: UIImage(systemName: "chevron.left.forwardslash.chevron.right")) { _ in view.apply(.code) },
                UIAction(title: "Wiki Link", image: UIImage(systemName: "link")) { _ in view.apply(.wikiLink) },
                UIAction(title: "Link", image: UIImage(systemName: "link.badge.plus")) { _ in view.apply(.link) },
            ])
            var actions = suggestedActions
            if range.length > 0 { actions.append(format) }
            return UIMenu(children: actions)
        }
    }
}

extension MarkdownTextView {
    /// The editor's text view, for tests.
    static func make(text: String, fontSize: CGFloat = 17) -> MarkdownTextView {
        let view = MarkdownTextView(style: MarkdownStyle(fontName: "", fontSize: fontSize, codeFontName: "", tint: .systemBlue))
        view.text = text
        view.restyleAll()
        return view
    }
}
#endif
