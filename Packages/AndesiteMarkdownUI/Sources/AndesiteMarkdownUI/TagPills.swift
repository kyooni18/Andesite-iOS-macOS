#if os(macOS)
import AppKit

/// Draws each `#tag` in the editor as a pill: the tag's text in the accent
/// colour (a TextKit rendering attribute, so the stored text and the
/// engine's own styling are untouched) on a soft capsule. Clicking a pill
/// reports its tag; the pointer becomes a hand over it.
@MainActor
final class TagPillController {
    var onOpenTag: ((String) -> Void)?

    private weak var textView: NSTextView?
    private let pillView = TagPillView()
    private var tagged: [(rects: [NSRect], name: String)] = []
    private var tinted: [NSTextRange] = []
    private var monitor: Any?
    private var pending = false

    func attach(to textView: NSTextView?) {
        NotificationCenter.default.removeObserver(self)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pillView.removeFromSuperview()
        self.textView = textView
        guard let textView else { return }

        textView.addSubview(pillView)
        for name in [NSText.didChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: name, object: textView)
        }
        textView.postsFrameChangedNotifications = true
        if let clip = textView.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(changed),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .mouseMoved]) { [weak self] event in
            self?.handle(event) ?? event
        }
        changed()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// Coalesces bursts of edits and scrolling into one update after the
    /// engine has restyled and laid out.
    @objc private func changed() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.update()
        }
    }

    private func update() {
        guard let textView, let layout = textView.textLayoutManager,
              let content = layout.textContentManager else { return }
        for range in tinted { layout.removeRenderingAttribute(.foregroundColor, for: range) }
        tinted = []
        tagged = []
        let origin = textView.textContainerOrigin
        let start = layout.documentRange.location
        for match in InlineTags.matches(in: textView.string) {
            guard let from = content.location(start, offsetBy: match.range.location),
                  let to = content.location(from, offsetBy: match.range.length),
                  let range = NSTextRange(location: from, end: to) else { continue }
            var rects: [NSRect] = []
            layout.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in
                rects.append(frame.offsetBy(dx: origin.x, dy: origin.y))
                return true
            }
            layout.addRenderingAttribute(.foregroundColor, value: NSColor.controlAccentColor, for: range)
            tinted.append(range)
            tagged.append((rects, match.name))
        }
        pillView.frame = textView.bounds
        pillView.pills = tagged.flatMap(\.rects)
    }

    /// A click on a pill opens its tag; hovering shows a pointing hand.
    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let textView, event.window === textView.window, !tagged.isEmpty else { return event }
        let point = textView.convert(event.locationInWindow, from: nil)
        guard textView.visibleRect.contains(point),
              let hit = tagged.first(where: { $0.rects.contains { $0.insetBy(dx: -3, dy: -1).contains(point) } }) else {
            return event
        }
        switch event.type {
        case .leftMouseDown where !event.modifierFlags.contains(.option):
            // Option-click places the caret inside the tag to edit it.
            onOpenTag?(hit.name)
            return nil
        case .mouseMoved:
            DispatchQueue.main.async { NSCursor.pointingHand.set() }
            return event
        default:
            return event
        }
    }
}

/// The capsules behind tags. Drawn over the text, so the fill is light
/// enough to keep glyphs crisp; it never takes clicks.
final class TagPillView: NSView {
    var pills: [NSRect] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
        for rect in pills where rect.intersects(dirtyRect) {
            let pill = rect.insetBy(dx: -4, dy: 1)
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        }
    }
}
#endif
