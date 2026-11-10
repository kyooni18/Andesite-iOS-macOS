import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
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

    public init() {}

    #if os(macOS)
    private weak var textView: NSTextView?
    private var observers: [NSObjectProtocol] = []
    private var lineStarts: [Int]?
    private var pendingLine: Int?
    private var lastTopLine: Int?
    private var updateScheduled = false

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
            if let line = self.pendingLine { self.reveal(line: line) } else { self.scheduleUpdate() }
        }
    }

    /// Coalesces a burst of scroll events into one report.
    private func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            guard let line = self.topLine, line != self.lastTopLine else { return }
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
    #elseif os(iOS)
    private weak var textView: UITextView?
    private var pendingLine: Int?
    private var lastTopLine: Int?
    private var updateScheduled = false

    /// Uses the editor's native find UI, including replacement and match navigation.
    public func presentFind(showingReplace: Bool = false) {
        guard let textView else { return }
        textView.isFindInteractionEnabled = true
        textView.findInteraction?.presentFindNavigator(showingReplace: showingReplace && textView.isEditable)
    }

    public func dismissFind() {
        textView?.findInteraction?.dismissFindNavigator()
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
        textView.isFindInteractionEnabled = true
        lastTopLine = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, let line = self.pendingLine else { return }
            self.reveal(line: line)
        }
    }

    /// Called as the editor scrolls; reports the top line once per burst.
    func scrolled() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            guard let line = self.topLine, line != self.lastTopLine else { return }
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
