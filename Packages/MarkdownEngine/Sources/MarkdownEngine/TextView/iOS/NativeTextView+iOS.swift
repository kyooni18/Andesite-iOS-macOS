#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit

/// The editor's text view on iOS: a TextKit 2 `UITextView` carrying the
/// state the shared coordinator reads from the Mac's `NativeTextView`, so
/// the same parser, styler, layout fragments and editing logic drive it.
final class NativeTextView: UITextView, UIGestureRecognizerDelegate {
    var configuration: MarkdownEditorConfiguration = .default
    weak var layoutBridge: LayoutBridge?
    var baseFont: UIFont = .systemFont(ofSize: UIFont.systemFontSize)
    /// Reading a note can still allow checking tasks, without enabling typing.
    var allowsReadOnlyTaskCheckboxToggling = false
    var suppressAutoRevealOnce = false
    var linkClickDidFire = false
    var linkClickDidNavigate = false
    var tableHorizontalScrollOffsets: [Int: CGFloat] = [:]
    /// Live horizontal scroller per block wider than the column (a long formula, a wide table).
    var wideTableOverlays: [Int: WideBlockOverlay] = [:]
    var onPasteImage: ((UIPasteboard) -> String?)?
    var wikiLinkPreview: ((String) -> UIViewController?)?
    var wikiPreviewRange: NSRange?
    /// A tap on something that isn't a link, a checkbox or text the engine
    /// knows (a `#tag`, say): return true to take it.
    var onTap: ((Int) -> Bool)?
    /// The text insets the embedder asked for; the header adds to the top,
    /// and `readingWidth` centers the column inside wider views (iPad).
    var baseInsets: UIEdgeInsets = .zero {
        didSet { if baseInsets != oldValue { applyInsets() } }
    }
    var readingWidth: CGFloat? {
        didSet {
            guard readingWidth != oldValue else { return }
            applyInsets()
            headerNeedsMeasure = true
            setNeedsLayout()
        }
    }
    private var headerMeasuredX: CGFloat = -1

    private var extraHorizontalInset: CGFloat {
        guard let readingWidth, bounds.width > 0 else { return 0 }
        let columnWidth = readingWidth + baseInsets.left + baseInsets.right
        return max(0, floor((bounds.width - columnWidth) / 2))
    }
    // MARK: Setup

    init() {
        // TextKit 2, as on the Mac.
        super.init(frame: .zero, textContainer: nil)
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
        MarkdownTextContainerRegistry.register(self)

        // Links, checkboxes and tags respond to a tap before the caret moves,
        // as a click does on the Mac.
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        addGestureRecognizer(tap)
        tapRecognizer = tap
        installWikiLinkPreview()

        let watcher = UILongPressGestureRecognizer(target: self, action: #selector(watchTouch(_:)))
        watcher.minimumPressDuration = 0
        watcher.allowableMovement = .greatestFiniteMagnitude
        watcher.cancelsTouchesInView = false
        watcher.delegate = self
        addGestureRecognizer(watcher)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private weak var tapRecognizer: UITapGestureRecognizer?

    // MARK: Undo
    // One undo stack per document, vended by the coordinator (as AppKit's
    // `undoManager(for:)` delegate method does on the Mac).

    override var undoManager: UndoManager? {
        (delegate as? NativeTextViewCoordinator)?.undoManager(for: self) ?? super.undoManager
    }

    // MARK: Placeholder

    let placeholderLabel = UILabel()
    var placeholder: NSAttributedString? {
        didSet {
            guard placeholder != oldValue else { return }
            placeholderLabel.attributedText = placeholder
            refreshPlaceholderVisibility()
        }
    }

    func refreshPlaceholderVisibility() {
        // The storage's length, not `text`, which copies the whole note.
        let hidden = placeholder == nil || textStorage.length > 0
        guard hidden != placeholderLabel.isHidden else { return }
        placeholderLabel.isHidden = hidden
        // Laid out only while shown.
        if !hidden { setNeedsLayout() }
    }

    // MARK: Header
    // The embedder's header (a note's title) sits above the text and
    // scrolls with it, as in the Mac's container view.

    private var headerHost: UIHostingController<AnyView>?
    private var headerHeight: CGFloat = 0
    /// The header is measured again only when its width changes or its
    /// content reports a new height, not on every layout pass: a scroll
    /// view lays out on every frame of scrolling.
    private var headerNeedsMeasure = true
    private var headerMeasuredWidth: CGFloat = -1

    func setHeader(_ header: AnyView?) {
        guard let header else {
            headerHost?.view.removeFromSuperview()
            headerHost = nil
            if headerHeight != 0 { headerHeight = 0; applyInsets() }
            return
        }
        // Its own height, reported when it changes (a title that wraps).
        let reporting = AnyView(header
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { [weak self] _ in
                self?.headerNeedsMeasure = true
                self?.setNeedsLayout()
            })
        if let headerHost {
            headerHost.rootView = reporting
        } else {
            let host = UIHostingController(rootView: reporting)
            host.view.backgroundColor = .clear
            host.sizingOptions = [.intrinsicContentSize]
            addSubview(host.view)
            headerHost = host
            headerNeedsMeasure = true
            setNeedsLayout()
        }
    }

    private func layoutHeader() {
        guard let view = headerHost?.view else { return }
        let extra = extraHorizontalInset
        let width = max(0, bounds.width - 2 * extra)
        guard headerNeedsMeasure || abs(width - headerMeasuredWidth) > 0.5 || abs(extra - headerMeasuredX) > 0.5 else { return }
        headerNeedsMeasure = false
        headerMeasuredWidth = width
        headerMeasuredX = extra
        let fitting = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        view.frame = CGRect(x: extra, y: 0, width: width, height: ceil(fitting.height))
        if abs(view.frame.height - headerHeight) > 0.5 {
            headerHeight = view.frame.height
            applyInsets()
        }
    }

    private func applyInsets() {
        var insets = baseInsets
        insets.top += headerHeight
        let extra = extraHorizontalInset
        insets.left += extra
        insets.right += extra
        if textContainerInset != insets { textContainerInset = insets }
    }

    private var styledWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        applyInsets()
        layoutHeader()
        // Images and tables are sized to the text width, which is only
        // known once the view is laid out (and changes on rotation):
        // restyle when it does, as the Mac does on a resize.
        let textWidth = textContainer.size.width
        if textWidth > 0, abs(textWidth - styledWidth) > 0.5 {
            styledWidth = textWidth
            DispatchQueue.main.async { [weak self] in
                guard let self, let coordinator = self.delegate as? NativeTextViewCoordinator,
                      !self.hasMarkedText() else { return }
                let full = NSRange(location: 0, length: self.textStorage.length)
                if full.length > 0 { coordinator.restyleParagraphs([full], in: self) }
                // Lay the whole note out at this width, as the Mac does after a
                // resize. Otherwise the content height is TextKit's estimate for
                // every paragraph not yet scrolled to, corrected as each one
                // appears: the scroll indicator's size and position jitter until
                // the note has been scrolled to the end once.
                if let layout = self.textLayoutManager {
                    layout.ensureLayout(for: layout.documentRange)
                    coordinator.didEnsureLayoutForCurrentDocument = true
                }
            }
        }
        guard !placeholderLabel.isHidden else { return }
        let inset = textContainerInset
        let padding = textContainer.lineFragmentPadding
        let width = bounds.width - inset.left - inset.right - 2 * padding
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: inset.left + padding, y: inset.top, width: width, height: size.height)
    }

    // MARK: Layout

    /// Blocks wider than the column (a long formula) scroll sideways in an overlay, as on the Mac.
    func updateWideTableOverlays() {
        let storage = textStorage
        guard let bridge = layoutBridge,
              let container = bridge.firstTextContainer,
              let tlm = textLayoutManager,
              let tcs = tlm.textContentManager as? NSTextContentStorage else {
            removeAllWideTableOverlays()
            return
        }
        var found: [(id: Int, range: NSRange, image: UIImage)] = []
        storage.enumerateAttribute(.scrollableBlockSourceID, in: NSRange(location: 0, length: storage.length), options: []) { value, range, _ in
            guard let id = value as? Int,
                  let image = storage.attribute(.latexImage, at: range.location, effectiveRange: nil) as? UIImage else { return }
            found.append((id, range, image))
        }
        guard !found.isEmpty else { removeAllWideTableOverlays(); return }

        var seen: Set<Int> = []
        for item in found {
            seen.insert(item.id)
            if let start = tcs.location(tcs.documentRange.location, offsetBy: item.range.location),
               let end = tcs.location(start, offsetBy: item.range.length),
               let textRange = NSTextRange(location: start, end: end) {
                tlm.ensureLayout(for: textRange)
            }
            let anchor = bridge.boundingRect(forCharacterRange: item.range, in: container)
            guard !anchor.isEmpty else { continue }
            let height = (storage.attribute(.scrollableBlockTotalHeight, at: item.range.location, effectiveRange: nil) as? CGFloat) ?? item.image.size.height
            let frame = CGRect(x: textContainerInset.left + anchor.minX,
                               y: textContainerInset.top + anchor.minY,
                               width: container.size.width, height: height)
            let overlay: WideBlockOverlay
            if let existing = wideTableOverlays[item.id] {
                overlay = existing
            } else {
                overlay = WideBlockOverlay(ownerTextView: self)
                addSubview(overlay)
                wideTableOverlays[item.id] = overlay
                overlay.onScroll = { [weak self] x in self?.tableHorizontalScrollOffsets[item.id] = x }
                overlay.frame = frame
                overlay.setImage(item.image)
                overlay.contentOffset.x = tableHorizontalScrollOffsets[item.id] ?? 0
            }
            if overlay.frame != frame { overlay.frame = frame }
            overlay.setImage(item.image)
            overlay.anchorTextLocation = item.range.location
        }
        for (id, overlay) in wideTableOverlays where !seen.contains(id) {
            overlay.removeFromSuperview()
            wideTableOverlays.removeValue(forKey: id)
        }
    }

    func removeAllWideTableOverlays() {
        for (_, overlay) in wideTableOverlays { overlay.removeFromSuperview() }
        wideTableOverlays.removeAll()
    }

    func ensureVisibleLayout() {
        textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    // MARK: Taps

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === tapRecognizer, other is UITapGestureRecognizer else { return false }
        // A task tap belongs to the checkbox, not UIKit's caret-placement tap.
        return taskCheckboxHit(at: containerPoint(gestureRecognizer.location(in: self))) != nil
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === tapRecognizer else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let point = gestureRecognizer.location(in: self)
        return taskCheckboxHit(at: containerPoint(point)) != nil || characterIndex(at: point).map(isTappable) == true
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        PlatformInput.last = .leftMouseDown
        PlatformInput.location = recognizer.location(in: nil)
        if taskCheckboxHit(at: containerPoint(point)) != nil {
            if isEditable || allowsReadOnlyTaskCheckboxToggling {
                _ = toggleTaskCheckboxIfHit(localPoint: point)
            }
            return
        }
        guard let index = characterIndex(at: point) else { return }
        let before = selectedRange
        if let link = textStorage.attribute(.link, at: index, effectiveRange: nil),
           let coordinator = delegate as? NativeTextViewCoordinator {
            linkClickDidFire = false
            linkClickDidNavigate = false
            let handled = coordinator.textView(self, clickedOnLink: link, at: index)
            if !handled, let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) {
                UIApplication.shared.open(url)
            }
            // A link tap is navigation, not caret placement: put the caret back.
            if linkClickDidNavigate {
                DispatchQueue.main.async { self.selectedRange = before }
            }
            return
        }
        if onTap?(index) == true {
            DispatchQueue.main.async { self.selectedRange = before }
        }
    }

    private func isTappable(_ index: Int) -> Bool {
        textStorage.attribute(.link, at: index, effectiveRange: nil) != nil || onTap != nil
    }

    private func containerPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
    }

    /// The character under `point` (in the text view's coordinates).
    func characterIndex(at point: CGPoint) -> Int? {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager else { return nil }
        let local = containerPoint(point)
        guard let fragment = tlm.textLayoutFragment(for: local) else { return nil }
        let inFragment = CGPoint(x: local.x - fragment.layoutFragmentFrame.minX,
                                 y: local.y - fragment.layoutFragmentFrame.minY)
        for line in fragment.textLineFragments where line.typographicBounds.contains(inFragment)
            || (inFragment.y >= line.typographicBounds.minY && inFragment.y <= line.typographicBounds.maxY) {
            let lineX = inFragment.x - line.typographicBounds.minX
            guard lineX >= 0, lineX <= line.typographicBounds.width else { return nil }
            let lineIndex = line.characterIndex(for: CGPoint(x: lineX, y: line.typographicBounds.midY - line.typographicBounds.minY))
            let fragmentStart = tcm.offset(from: tcm.documentRange.location, to: fragment.rangeInElement.location)
            let index = fragmentStart + lineIndex
            guard index >= 0, index < textStorage.length else { return nil }
            return index
        }
        return nil
    }

    // MARK: Commands

    /// The embedder's keyboard shortcuts; `onKeyCommand` runs them.
    var embedderKeyCommands: [UIKeyCommand] = []
    var onKeyCommand: ((UIKeyCommand) -> Void)?

    /// ⇧⇥ steps back a table cell; disabled elsewhere, so the key keeps its usual meaning.
    private lazy var tableBacktab: UIKeyCommand = {
        let command = UIKeyCommand(title: "Previous Table Cell", action: #selector(backtabTableCell(_:)),
                                   input: "\t", modifierFlags: .shift)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }()

    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + embedderKeyCommands + [tableBacktab]
    }

    @objc private func backtabTableCell(_ command: UIKeyCommand) {
        _ = MarkdownTableEditing.applyBacktab(to: self)
    }

    override func validate(_ command: UICommand) {
        super.validate(command)
        guard command.action == #selector(backtabTableCell(_:)) else { return }
        let location = selectedRange.location
        let inTable = isEditable && MarkdownTableEditing.edit(.backtab, in: text ?? "", at: location) != nil
        command.attributes = inTable ? [] : .disabled
    }

    @objc func runEmbedderKeyCommand(_ command: UIKeyCommand) {
        onKeyCommand?(command)
    }

    // ⌘B, ⌘I and the edit menu's Bold and Italic write Markdown, through
    // the engine's own commands, as on the Mac.
    override func toggleBoldface(_ sender: Any?) {
        (delegate as? NativeTextViewCoordinator)?.didMarkdownBold(sender)
    }
    override func toggleItalics(_ sender: Any?) {
        (delegate as? NativeTextViewCoordinator)?.didMarkdownItalic(sender)
    }
    override func toggleUnderline(_ sender: Any?) {}

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(toggleBoldface(_:)), #selector(toggleItalics(_:)): return isEditable
        case #selector(toggleUnderline(_:)): return false
        default: return super.canPerformAction(action, withSender: sender)
        }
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

    /// A touch that only stops a scroll, or drags too little to start one,
    /// must not read as a tap that focuses the text and raises the keyboard.
    private var touchIsNotATap = false

    override var canBecomeFirstResponder: Bool {
        !touchIsNotATap && super.canBecomeFirstResponder
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        PlatformInput.last = .leftMouseDown
        if let touch = touches.first { PlatformInput.location = touch.location(in: nil) }
        super.touchesBegan(touches, with: event)
    }

    private var touchStart: CGPoint?
    private var touchStartOffset: CGFloat = 0

    /// Watches every touch without taking part (touches may never reach this
    /// view's own touch methods once the scroll view claims them).
    @objc private func watchTouch(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            touchStart = recognizer.location(in: nil)
            touchStartOffset = contentOffset.y
            touchIsNotATap = !isFirstResponder && (isDragging || isDecelerating)
        case .changed:
            if let start = touchStart {
                let now = recognizer.location(in: nil)
                if hypot(now.x - start.x, now.y - start.y) > 3 || abs(contentOffset.y - touchStartOffset) > 1 {
                    touchIsNotATap = true
                }
            }
        case .ended, .cancelled, .failed:
            // Focus from the tap is decided during this run loop pass.
            DispatchQueue.main.async { [weak self] in self?.touchIsNotATap = false }
        default: break
        }
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        PlatformInput.last = .keyDown
        super.setMarkedText(markedText, selectedRange: selectedRange)
        // Every composition change, including the one that empties it.
        (delegate as? NativeTextViewCoordinator)?.syncComposingText(self)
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

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // As the Mac's appearance change: the highlighter re-themes.
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle,
           let name = configuration.services.syntaxHighlighter.appearanceDidChangeNotification {
            NotificationCenter.default.post(name: name, object: self)
        }
    }
}
#endif
