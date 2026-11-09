#if os(iOS)
import UIKit

/// The iOS Markdown editor's text view: Markdown source with syntax
/// highlighting, formatting commands (toolbar, ⌘B/⌘I and the edit menu),
/// list continuation on Return, and tappable links and tags.
///
/// Styling only ever changes attributes, never characters, and waits while
/// an input method (Korean, Japanese, Chinese…) is composing, so marked
/// text is never disturbed.
final class MarkdownTextView: UITextView {
    var style: MarkdownStyle {
        didSet { if style != oldValue { restyleAll() } }
    }
    /// A tapped link, wiki link, embed or tag.
    var onOpenLink: ((MarkdownLinkTarget) -> Void)?
    /// After every change to the text that is not mid-composition.
    var onTextChange: ((String) -> Void)?

    private(set) var blocks = MarkdownBlocks()
    /// Where edits happened since the last restyle (while composing).
    private var pendingRange: NSRange?
    private var isRestyling = false
    private let linkTap = UITapGestureRecognizer()

    init(style: MarkdownStyle) {
        self.style = style
        super.init(frame: .zero, textContainer: nil)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func configure() {
        backgroundColor = .systemBackground
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        // The source must stay exactly as typed.
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        autocapitalizationType = .sentences
        allowsEditingTextAttributes = false
        adjustsFontForContentSizeCategory = false
        textContainer.lineFragmentPadding = 0
        textDragInteraction?.isEnabled = true
        textStorage.delegate = self
        typingAttributes = MarkdownStyler(style: style, traits: traitCollection).baseAttributes
        linkTap.addTarget(self, action: #selector(tapped(_:)))
        linkTap.delegate = self
        addGestureRecognizer(linkTap)
        inputAccessoryView = MarkdownKeyboardBar(textView: self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (view: MarkdownTextView, _) in
            view.restyleAll()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A readable line length on wide screens (iPad, landscape).
        let horizontal = max(16, (bounds.width - 760) / 2)
        let insets = UIEdgeInsets(top: 16, left: horizontal, bottom: 40, right: horizontal)
        if textContainerInset != insets { textContainerInset = insets }
    }

    // MARK: Text

    /// Replaces the text with `text` as one undoable edit of only the part
    /// that differs, keeping the selection where it was.
    func setMarkdown(_ text: String) {
        let current = self.text ?? ""
        guard text != current else { return }
        if current.isEmpty || !isFirstResponder && undoManager?.canUndo != true {
            let selection = selectedRange
            self.text = text
            restyleAll()
            selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
            return
        }
        let (range, replacement) = Self.difference(from: current, to: text)
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = self.textRange(from: start, to: end) else { return }
        let selection = selectedRange
        replace(textRange, withText: replacement)
        restyleAfterEdit()
        let delta = (replacement as NSString).length - range.length
        if selection.location >= NSMaxRange(range) {
            selectedRange = NSRange(location: selection.location + delta, length: selection.length)
        } else if selection.location > range.location {
            selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
        }
    }

    /// The smallest single range of `old` to replace to get `new`.
    static func difference(from old: String, to new: String) -> (NSRange, String) {
        let a = old as NSString, b = new as NSString
        var prefix = 0
        let shortest = min(a.length, b.length)
        while prefix < shortest, a.character(at: prefix) == b.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < shortest - prefix,
              a.character(at: a.length - 1 - suffix) == b.character(at: b.length - 1 - suffix) { suffix += 1 }
        // Don't split a surrogate pair.
        if prefix > 0, UTF16.isLeadSurrogate(a.character(at: prefix - 1)) { prefix -= 1 }
        if suffix > 0, a.length - suffix < a.length, UTF16.isTrailSurrogate(a.character(at: a.length - suffix)) { suffix -= 1 }
        let range = NSRange(location: prefix, length: a.length - prefix - suffix)
        return (range, b.substring(with: NSRange(location: prefix, length: b.length - prefix - suffix)))
    }

    // MARK: Styling

    func restyleAll() {
        typingAttributes = MarkdownStyler(style: style, traits: traitCollection).baseAttributes
        blocks = MarkdownHighlighter.blocks(in: textStorage.string as NSString)
        restyle(NSRange(location: 0, length: textStorage.length))
    }

    private func restyle(_ range: NSRange) {
        guard textStorage.length > 0 else { return }
        isRestyling = true
        defer { isRestyling = false }
        let selection = selectedRange
        MarkdownStyler(style: style, traits: traitCollection).apply(to: textStorage, range: range, blocks: blocks)
        if selectedRange != selection { selectedRange = selection }
    }

    /// Restyles after an edit: the edited lines, or everything when a code
    /// fence or the frontmatter changed shape.
    fileprivate func restyleAfterEdit() {
        guard markedTextRange == nil, let edited = pendingRange else { return }
        pendingRange = nil
        let old = blocks
        blocks = MarkdownHighlighter.blocks(in: textStorage.string as NSString)
        if old.all.count != blocks.all.count || zip(old.all, blocks.all).contains(where: { !sameStart($0.0, $0.1, edited) }) {
            restyle(NSRange(location: 0, length: textStorage.length))
        } else {
            // Blocks that grew or shrank with the edit are restyled whole.
            var range = edited
            for block in blocks.all where NSIntersectionRange(block, edited).length > 0 || NSLocationInRange(edited.location, block) {
                range = NSUnionRange(range, block)
            }
            restyle(range)
        }
        typingAttributes = typingAttributesForCaret()
    }

    /// A block either starts before the edit (same start) or was shifted by it.
    private func sameStart(_ a: NSRange, _ b: NSRange, _ edited: NSRange) -> Bool {
        a.location == b.location || (a.location >= edited.location && b.location >= edited.location)
    }

    /// New text after a heading or code is plain until restyled; start it plain.
    private func typingAttributesForCaret() -> [NSAttributedString.Key: Any] {
        var attributes = MarkdownStyler(style: style, traits: traitCollection).baseAttributes
        if selectedRange.location > 0, selectedRange.location <= textStorage.length {
            let previous = textStorage.attributes(at: selectedRange.location - 1, effectiveRange: nil)
            if let font = previous[.font] { attributes[.font] = font }
        }
        return attributes
    }

    func textDidChange() {
        restyleAfterEdit()
        guard markedTextRange == nil else { return }
        onTextChange?(text ?? "")
    }

    override func unmarkText() {
        super.unmarkText()
        // Composition ended: style and report what was composed.
        textDidChange()
    }

    // MARK: Formatting

    func apply(_ format: MarkdownFormat) {
        if markedTextRange != nil { unmarkText() }
        perform(MarkdownFormatting.edit(format, in: text ?? "", selection: selectedRange))
    }

    func perform(_ edit: MarkdownEdit) {
        guard let start = position(from: beginningOfDocument, offset: edit.range.location),
              let end = position(from: start, offset: edit.range.length),
              let range = textRange(from: start, to: end) else { return }
        // One undo step, with the selection put back on undo.
        undoManager?.beginUndoGrouping()
        replace(range, withText: edit.replacement)
        undoManager?.endUndoGrouping()
        textDidChange()
        selectedRange = edit.selection
        scrollRangeToVisible(edit.selection)
    }

    // ⌘B / ⌘I and the edit menu's Bold and Italic write Markdown.
    override func toggleBoldface(_ sender: Any?) { apply(.bold) }
    override func toggleItalics(_ sender: Any?) { apply(.italic) }
    override func toggleUnderline(_ sender: Any?) {}

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(toggleBoldface(_:)), #selector(toggleItalics(_:)): return isEditable
        case #selector(toggleUnderline(_:)): return false
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        let commands: [(String, UIKeyModifierFlags, MarkdownFormat, String)] = [
            ("k", .command, .link, "Link"),
            ("k", [.command, .shift], .wikiLink, "Wiki Link"),
            ("e", .command, .code, "Code"),
            ("l", .command, .checklist, "Checklist"),
            ("x", [.command, .shift], .strikethrough, "Strikethrough"),
            ("h", [.command, .shift], .highlight, "Highlight"),
            ("]", [.command, .alternate], .indent, "Indent"),
            ("[", [.command, .alternate], .outdent, "Outdent"),
        ]
        return (super.keyCommands ?? []) + commands.map { input, flags, format, _ in
            let command = UIKeyCommand(title: format.title, action: #selector(keyFormat(_:)), input: input,
                                       modifierFlags: flags, propertyList: format.rawValue)
            command.wantsPriorityOverSystemBehavior = true
            return command
        } + [UIKeyCommand(title: MarkdownFormat.heading.title, action: #selector(keyFormat(_:)), input: "h", modifierFlags: [.command, .alternate],
                          propertyList: MarkdownFormat.heading.rawValue)]
    }

    @objc private func keyFormat(_ command: UIKeyCommand) {
        guard let raw = command.propertyList as? String, let format = MarkdownFormat(rawValue: raw) else { return }
        apply(format)
    }

    // MARK: Links

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let target = link(at: recognizer.location(in: self)) else { return }
        onOpenLink?(target)
    }

    /// The link under `point`, if the point is on its text.
    func link(at point: CGPoint) -> MarkdownLinkTarget? {
        guard textStorage.length > 0, let position = closestPosition(to: point) else { return nil }
        let offset = self.offset(from: beginningOfDocument, to: position)
        for index in [offset, offset - 1] where index >= 0 && index < textStorage.length {
            var effective = NSRange()
            guard let box = textStorage.attribute(.andesiteLink, at: index, effectiveRange: &effective) as? LinkBox,
                  let start = self.position(from: beginningOfDocument, offset: effective.location),
                  let end = self.position(from: start, offset: effective.length),
                  let range = textRange(from: start, to: end) else { continue }
            if selectionRects(for: range).contains(where: { $0.rect.insetBy(dx: -4, dy: -4).contains(point) }) {
                return box.target
            }
        }
        return nil
    }

}

extension MarkdownTextView: NSTextStorageDelegate {
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters), !isRestyling else { return }
        if let pending = pendingRange {
            // Shift what was pending by this edit, then take both.
            var shifted = pending
            if pending.location >= editedRange.location { shifted.location = max(editedRange.location, pending.location + delta) }
            else { shifted.length = max(0, pending.length + delta) }
            let end = min(textStorage.length, max(NSMaxRange(shifted), NSMaxRange(editedRange)))
            let start = min(shifted.location, editedRange.location)
            pendingRange = NSRange(location: start, length: max(0, end - start))
        } else {
            pendingRange = editedRange
        }
    }
}

extension MarkdownTextView: UIGestureRecognizerDelegate {
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === linkTap else { return super.gestureRecognizerShouldBegin(recognizer) }
        return link(at: recognizer.location(in: self)) != nil
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    /// A tap on a link opens it instead of placing the caret there.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === linkTap && other is UITapGestureRecognizer && other.view === self
    }
}
#endif
