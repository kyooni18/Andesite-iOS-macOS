#if os(iOS) || os(visionOS)
import UIKit

/// The editor's text view on iOS: a TextKit 2 `UITextView` carrying the
/// state the shared coordinator reads from the Mac's `NativeTextView`.
final class NativeTextView: UITextView {
    var configuration: MarkdownEditorConfiguration = .default
    weak var layoutBridge: LayoutBridge?
    var baseFont: UIFont = .systemFont(ofSize: UIFont.systemFontSize)
    var suppressAutoRevealOnce = false
    var linkClickDidFire = false
    var linkClickDidNavigate = false
    var tableHorizontalScrollOffsets: [Int: CGFloat] = [:]
    var onPasteImage: ((UIPasteboard) -> String?)?

    // MARK: Placeholder

    let placeholderLabel = UILabel()
    var placeholder: NSAttributedString? {
        didSet {
            placeholderLabel.attributedText = placeholder
            refreshPlaceholderVisibility()
        }
    }

    init() {
        super.init(frame: .zero, textContainer: nil)
        // `UITextView(usingTextLayoutManager:)` is the designated way to get
        // TextKit 2; `init(frame:textContainer: nil)` also does on iOS 16+.
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
        MarkdownTextContainerRegistry.register(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshPlaceholderVisibility() {
        placeholderLabel.isHidden = placeholder == nil || !(text ?? "").isEmpty
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = textContainerInset
        let padding = textContainer.lineFragmentPadding
        let width = bounds.width - inset.left - inset.right - 2 * padding
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: inset.left + padding, y: inset.top, width: width, height: size.height)
    }

    // MARK: Wide tables
    // The Mac scrolls wide tables sideways in an overlay; here they wrap.
    func updateWideTableOverlays() {}

    func ensureVisibleLayout() {
        guard let tlm = textLayoutManager else { return }
        tlm.textViewportLayoutController.layoutViewport()
    }

    // MARK: Typing vs. touches
    // The shared selection logic asks AppKit's current event whether the
    // caret moved by typing or by a click (a click onto a link previews
    // nothing). Record which one the last input was.

    override func insertText(_ text: String) {
        PlatformInput.last = .keyDown
        super.insertText(text)
    }

    override func deleteBackward() {
        PlatformInput.last = .keyDown
        super.deleteBackward()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        PlatformInput.last = .keyDown
        super.pressesBegan(presses, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        PlatformInput.last = .leftMouseDown
        if let touch = touches.first { PlatformInput.location = touch.location(in: nil) }
        super.touchesBegan(touches, with: event)
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        PlatformInput.last = .keyDown
        super.setMarkedText(markedText, selectedRange: selectedRange)
        // As on the Mac: composition mutates the storage without a change
        // notification, so restyle the marked paragraph.
        guard hasMarkedText(), let coord = delegate as? NativeTextViewCoordinator else { return }
        let marked = markedRange()
        guard marked.location != NSNotFound, marked.length > 0 else { return }
        coord.parseGeneration &+= 1
        coord.backtickCensusNeedsRescan = true
        let paragraph = (string as NSString).paragraphRange(for: marked)
        coord.restyleParagraphs([paragraph], in: self)
    }
}
#endif
