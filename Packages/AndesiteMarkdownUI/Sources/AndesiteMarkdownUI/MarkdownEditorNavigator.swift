import Foundation
#if os(macOS)
import AppKit
import MarkdownEngine
#elseif os(iOS)
import UIKit
import MarkdownEngine
#endif

/// Moves around a `SegnoMarkdownEditor` from outside it, by line of the
/// Markdown source (1-based). Wiki-link adaptation never adds or removes
/// line breaks, so source lines are editor lines.
///
///     let navigator = MarkdownEditorNavigator()
///     SegnoMarkdownEditor(text: $text, navigator: navigator)
///     navigator.onTopLineChange = { line in … }   // as the user scrolls
///     navigator.reveal(line: 42)                  // e.g. a heading
@MainActor
public final class MarkdownEditorNavigator {
    /// Called with the first visible line whenever scrolling or editing changes it.
    public var onTopLineChange: ((Int) -> Void)?
    /// Called with the vertical scroll offset whenever it changes (not while
    /// a remembered offset is being restored).
    public var onScrollOffsetChange: ((CGFloat) -> Void)?
    /// A remembered offset to scroll to once the editor is on screen and laid out.
    public var restoreOffset: CGFloat?

    /// Edit ▸ Find (⌘F) reached the editor; show the find bar.
    public var onFindRequested: (() -> Void)?

    public init() {}

    private var isRestoring = false

    /// Applies `restoreOffset`, retrying while the text is still being laid out.
    private func beginRestore() {
        guard let target = restoreOffset, pendingLine == nil else { return }
        restoreOffset = nil
        isRestoring = true
        let delays: [Double] = [0, 0.05, 0.15, 0.3]
        for (index, delay) in delays.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isRestoring else { return }
                let landed = self.applyOffset(target)
                if landed || index == delays.count - 1 {
                    self.isRestoring = false
                    self.reportOffset()
                    self.lastTopLine = nil
                    self.scheduleReport()
                }
            }
        }
    }

    private func reportOffset() {
        guard !isRestoring, let offset = currentOffset else { return }
        onScrollOffsetChange?(offset)
    }

    #if os(macOS)
    private weak var textView: NSTextView?
    private var observers: [NSObjectProtocol] = []
    private var lineStarts: [Int]?
    private var pendingLine: Int?
    private var lastTopLine: Int?
    private var updateScheduled = false

    private var currentOffset: CGFloat? { textView?.enclosingScrollView?.contentView.bounds.origin.y }

    private func scheduleReport() { scheduleUpdate() }

    /// Returns whether the offset was reached.
    private func applyOffset(_ target: CGFloat) -> Bool {
        guard let scroll = textView?.enclosingScrollView, scroll.frame.width > 0 else { return false }
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: target))
        scroll.reflectScrolledClipView(clip)
        return abs(clip.bounds.origin.y - target) < 1
    }

    /// Scrolls `line` to the top of the editor and puts the caret at its
    /// start. Before the editor is on screen, it happens once it is.
    public func reveal(line: Int) {
        guard let textView, textView.window != nil else {
            pendingLine = line
            return
        }
        pendingLine = nil
        let starts = lineOffsets(textView)
        let offset = starts[min(max(line, 1), starts.count) - 1]
        textView.setSelectedRange(NSRange(location: offset, length: 0))
        if let layout = textView.textLayoutManager, let content = layout.textContentManager,
           let location = content.location(content.documentRange.location, offsetBy: offset),
           let before = NSTextRange(location: content.documentRange.location, end: location) {
            layout.ensureLayout(for: before)
            if let fragment = layout.textLayoutFragment(for: location) {
                let y = fragment.layoutFragmentFrame.minY + textView.textContainerOrigin.y
                textView.scroll(NSPoint(x: 0, y: max(0, y - 8)))
            }
        } else {
            textView.scrollRangeToVisible(NSRange(location: offset, length: 0))
        }
        textView.window?.makeFirstResponder(textView)
        scheduleUpdate()
    }

    /// The first line at least partly visible.
    public var topLine: Int? {
        guard let textView, let layout = textView.textLayoutManager, let content = layout.textContentManager else { return nil }
        let point = CGPoint(x: 0, y: max(0, textView.visibleRect.minY - textView.textContainerOrigin.y + 12))
        guard let fragment = layout.textLayoutFragment(for: point) else { return nil }
        let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        return line(at: offset, in: lineOffsets(textView))
    }

    func attach(to textView: NSTextView?) {
        guard textView !== self.textView else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        lineStarts = nil
        lastTopLine = nil
        self.textView = textView
        guard let textView else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .markdownEditorFindRequested, object: textView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFindRequested?() }
        })
        if let clip = textView.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleUpdate() }
            })
        }
        if let storage = textView.textStorage {
            observers.append(center.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.lineStarts = nil
                    self?.scheduleUpdate()
                }
            })
        }
        // Let the editor lay out its text first.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let line = self.pendingLine { self.reveal(line: line) } else { self.beginRestore(); self.scheduleUpdate() }
        }
    }

    /// Coalesces a burst of scroll events into one report.
    private func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            self.reportOffset()
            guard !self.isRestoring, let line = self.topLine, line != self.lastTopLine else { return }
            self.lastTopLine = line
            self.onTopLineChange?(line)
        }
    }

    /// UTF-16 offset of each line's start; cached until the text changes.
    private func lineOffsets(_ textView: NSTextView) -> [Int] {
        if let lineStarts { return lineStarts }
        let text = textView.string as NSString
        var starts = [0]
        var index = 0
        while index < text.length {
            let found = text.range(of: "\n", options: .literal, range: NSRange(location: index, length: text.length - index))
            guard found.location != NSNotFound else { break }
            index = NSMaxRange(found)
            starts.append(index)
        }
        lineStarts = starts
        return starts
    }

    private func line(at offset: Int, in starts: [Int]) -> Int {
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    // MARK: Find

    private var currentFindRange: NSRange?
    private var paintedFindRanges: [NSTextRange] = []

    /// Selects a match without moving focus away from the find field.
    public func find(_ query: String, step: Int = 0) -> (current: Int, total: Int) {
        guard let textView else { return (0, 0) }
        let matches = MarkdownFind.matches(in: textView.string, query: query)
        guard let index = MarkdownFind.index(in: matches, selection: textView.selectedRange(), step: step) else {
            currentFindRange = nil
            paintFind([], current: nil)
            return (0, 0)
        }
        textView.setSelectedRange(matches[index])
        textView.scrollRangeToVisible(matches[index])
        currentFindRange = matches[index]
        paintFind(matches, current: matches[index])
        return (index + 1, matches.count)
    }

    /// Replaces the selected match (or all) as one undoable edit.
    public func replaceMatch(_ query: String, with replacement: String, all: Bool = false) -> (current: Int, total: Int) {
        guard let textView, textView.isEditable, !textView.hasMarkedText() else { return find(query) }
        let matches = MarkdownFind.matches(in: textView.string, query: query)
        let targets: [NSRange]
        if all {
            targets = matches.reversed()
        } else if let selected = matches.first(where: { $0 == textView.selectedRange() }) {
            targets = [selected]
        } else {
            return find(query)
        }
        guard !targets.isEmpty else { return (0, 0) }
        textView.undoManager?.beginUndoGrouping()
        for range in targets {
            EditorFormatting.perform(MarkdownEdit(range: range, replacement: replacement,
                selection: NSRange(location: range.location + (replacement as NSString).length, length: 0)), on: textView)
        }
        textView.undoManager?.endUndoGrouping()
        return find(query)
    }

    /// The floating panel overlays the page on the Mac; nothing to reserve.
    public func reserveFindPanel(height: CGFloat) {}

    public func closeFind() {
        currentFindRange = nil
        paintFind([], current: nil)
        guard let textView else { return }
        textView.setSelectedRange(NSRange(location: textView.selectedRange().location, length: 0))
    }

    /// Painted as rendering attributes, so search never touches the Markdown styling.
    private func paintFind(_ matches: [NSRange], current: NSRange?) {
        guard let layout = textView?.textLayoutManager, let content = layout.textContentManager else { return }
        for range in paintedFindRanges { layout.removeRenderingAttribute(.backgroundColor, for: range) }
        paintedFindRanges = []
        let start = content.documentRange.location
        for match in matches.prefix(1000) {
            guard let from = content.location(start, offsetBy: match.location),
                  let to = content.location(from, offsetBy: match.length),
                  let range = NSTextRange(location: from, end: to) else { continue }
            let alpha: CGFloat = match == current ? 0.6 : 0.28
            layout.addRenderingAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(alpha), for: range)
            paintedFindRanges.append(range)
        }
    }
    #elseif os(iOS)
    private weak var textView: UITextView?
    private var pendingLine: Int?
    private var lastTopLine: Int?
    private var updateScheduled = false

    private var currentOffset: CGFloat? { textView?.contentOffset.y }

    private func scheduleReport() { scrolled() }

    /// Called synchronously on every scroll frame with how far the text is
    /// scrolled below its resting top (0 at rest, negative while pulled
    /// down), for chrome that tracks the scroll position frame by frame.
    public var onLiveScroll: ((CGFloat) -> Void)?

    /// Space the embedder's floating bars cover, kept clear of the text at rest.
    private var chromeInsets: (top: CGFloat, bottom: CGFloat) = (0, 0)

    /// Reserves `top` and `bottom` for floating bars drawn over a full-bleed
    /// editor. The text scrolls under them; the scroll view's own safe-area
    /// adjustment is turned off, so these are the only outer insets.
    public func setChromeInsets(top: CGFloat, bottom: CGFloat) {
        let old = chromeInsets
        chromeInsets = (top, bottom)
        guard let textView else { return }
        applyChromeInsets(to: textView, old: old)
    }

    private func applyChromeInsets(to textView: UITextView, old: (top: CGFloat, bottom: CGFloat)) {
        let wasAtTop = textView.contentOffset.y <= -textView.adjustedContentInset.top + 0.5
        textView.contentInsetAdjustmentBehavior = .never
        textView.contentInset.top = chromeInsets.top
        textView.contentInset.bottom += chromeInsets.bottom - old.bottom
        textView.verticalScrollIndicatorInsets.top = chromeInsets.top
        textView.verticalScrollIndicatorInsets.bottom += chromeInsets.bottom - old.bottom
        if wasAtTop { textView.contentOffset.y = -chromeInsets.top }
        reportLiveScroll()
        // The keyboard (and its toolbar) just came up over the text: bring
        // the caret back into comfortable view above them.
        if chromeInsets.bottom > old.bottom { textView.keepCaretComfortablyVisible() }
    }

    private func reportLiveScroll() {
        guard let textView else { return }
        onLiveScroll?(textView.contentOffset.y + textView.adjustedContentInset.top)
    }

    /// Scrolls back to the top of the note.
    public func scrollToTop() {
        guard let textView else { return }
        textView.setContentOffset(CGPoint(x: 0, y: -textView.adjustedContentInset.top), animated: true)
    }

    /// Returns whether the offset was reached.
    private func applyOffset(_ target: CGFloat) -> Bool {
        guard let textView, textView.window != nil, textView.bounds.height > 0 else { return false }
        textView.layoutIfNeeded()
        let maxY = max(-textView.adjustedContentInset.top,
                       textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
        let y = min(max(target, -textView.adjustedContentInset.top), maxY)
        textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        return abs(y - target) < 1
    }

    private var findPanelHeight: CGFloat = 0
    private var currentFindRange: NSRange?
    private let findHighlight = CAShapeLayer()

    /// Selects a match without moving focus away from a floating search field.
    public func find(_ query: String, step: Int = 0) -> (current: Int, total: Int) {
        guard let textView else { return (0, 0) }
        let matches = MarkdownFind.matches(in: textView.text ?? "", query: query)
        guard let index = MarkdownFind.index(in: matches, selection: textView.selectedRange, step: step) else {
            currentFindRange = nil
            paintFindMatch()
            textView.selectedRange = NSRange(location: textView.selectedRange.location, length: 0)
            return (0, 0)
        }
        textView.selectedRange = matches[index]
        textView.scrollRangeToVisible(matches[index])
        currentFindRange = matches[index]
        paintFindMatch()
        return (index + 1, matches.count)
    }

    /// Reuses formatting's native editing path, preserving undo and wiki-link metadata.
    public func replaceMatch(_ query: String, with replacement: String, all: Bool = false) -> (current: Int, total: Int) {
        guard let textView, textView.isEditable, textView.markedTextRange == nil else {
            return find(query)
        }
        let matches = MarkdownFind.matches(in: textView.text ?? "", query: query)
        let targets: [NSRange]
        if all {
            targets = matches.reversed()
        } else if let selected = matches.first(where: { $0 == textView.selectedRange }) {
            targets = [selected]
        } else {
            // Select first; replacement always acts on the visibly selected match.
            return find(query)
        }
        guard !targets.isEmpty else { return (0, 0) }
        textView.undoManager?.beginUndoGrouping()
        for range in targets {
            EditorFormatting.perform(MarkdownEdit(range: range, replacement: replacement,
                selection: NSRange(location: range.location + (replacement as NSString).length, length: 0)), on: textView)
        }
        textView.undoManager?.endUndoGrouping()
        return find(query)
    }

    /// Keep the last match scrollable above the floating panel without resizing the editor.
    public func reserveFindPanel(height: CGFloat) {
        guard let textView else { return }
        let delta = max(0, height) - findPanelHeight
        findPanelHeight = max(0, height)
        textView.contentInset.bottom += delta
        textView.verticalScrollIndicatorInsets.bottom += delta
    }

    public func closeFind() {
        reserveFindPanel(height: 0)
        currentFindRange = nil
        findHighlight.removeFromSuperlayer()
        guard let textView else { return }
        textView.selectedRange = NSRange(location: textView.selectedRange.location, length: 0)
    }

    /// Paint independently of text attributes, so search cannot erase Markdown styling.
    private func paintFindMatch() {
        guard let textView else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let range = currentFindRange, NSMaxRange(range) <= textView.textStorage.length,
              let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length),
              let textRange = textView.textRange(from: start, to: end) else {
            findHighlight.path = nil
            return
        }
        let path = UIBezierPath()
        for selection in textView.selectionRects(for: textRange) where !selection.rect.isEmpty {
            path.append(UIBezierPath(roundedRect: selection.rect.insetBy(dx: -1, dy: -1), cornerRadius: 3))
        }
        findHighlight.path = path.cgPath
        findHighlight.fillColor = UIColor.systemYellow.resolvedColor(with: textView.traitCollection)
            .withAlphaComponent(0.3).cgColor
        if findHighlight.superlayer !== textView.layer { textView.layer.addSublayer(findHighlight) }
    }

    /// Scrolls `line` to the top of the editor and puts the caret at its
    /// start. Before the editor is on screen, it happens once it is.
    public func reveal(line: Int) {
        guard let textView, textView.window != nil else {
            pendingLine = line
            return
        }
        pendingLine = nil
        let starts = Self.lineOffsets(textView.text ?? "")
        let offset = starts[min(max(line, 1), starts.count) - 1]
        textView.selectedRange = NSRange(location: offset, length: 0)
        guard let position = textView.position(from: textView.beginningOfDocument, offset: offset) else { return }
        // Layout is lazy far from what's on screen: scroll there, then correct.
        for pass in 0..<2 {
            let caret = textView.caretRect(for: position)
            let maxY = max(0, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
            let y = min(max(-textView.adjustedContentInset.top, caret.minY - textView.textContainerInset.top), maxY)
            textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            if pass == 0 { textView.layoutIfNeeded() }
        }
        scrolled()
    }

    /// The first line at least partly visible.
    public var topLine: Int? {
        guard let textView else { return nil }
        let point = CGPoint(x: textView.textContainerInset.left + 1,
                            y: textView.contentOffset.y + textView.adjustedContentInset.top + 4)
        guard let position = textView.closestPosition(to: point) else { return nil }
        let offset = textView.offset(from: textView.beginningOfDocument, to: position)
        return Self.line(at: offset, in: Self.lineOffsets(textView.text ?? ""))
    }

    func attach(to textView: UITextView) {
        guard textView !== self.textView else { return }
        self.textView = textView
        findHighlight.removeFromSuperlayer()
        currentFindRange = nil
        findPanelHeight = 0
        lastTopLine = nil
        applyChromeInsets(to: textView, old: (0, 0))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let line = self.pendingLine else { self.beginRestore(); return }
            self.reveal(line: line)
        }
    }

    /// Called as the editor scrolls; reports the top line once per burst.
    func scrolled() {
        reportLiveScroll()
        paintFindMatch()
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            self.reportOffset()
            guard !self.isRestoring, let line = self.topLine, line != self.lastTopLine else { return }
            self.lastTopLine = line
            self.onTopLineChange?(line)
        }
    }

    static func lineOffsets(_ text: String) -> [Int] {
        let ns = text as NSString
        var starts = [0]
        var index = 0
        while index < ns.length {
            let found = ns.range(of: "\n", options: .literal, range: NSRange(location: index, length: ns.length - index))
            guard found.location != NSNotFound else { break }
            index = NSMaxRange(found)
            starts.append(index)
        }
        return starts
    }

    static func line(at offset: Int, in starts: [Int]) -> Int {
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }
    #else
    public func reveal(line: Int) {}
    public var topLine: Int? { nil }
    #endif
}
