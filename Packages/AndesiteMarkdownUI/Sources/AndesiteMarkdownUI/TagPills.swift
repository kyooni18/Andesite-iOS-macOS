#if os(macOS)
import AppKit

/// Draws each `#tag` in the editor as a pill: the tag's text in the accent
/// colour (a TextKit rendering attribute, so the stored text and the
/// engine's own styling are untouched) on a soft capsule. Clicking a pill
/// reports its tag; the pointer becomes a hand over it.
@MainActor
final class TagPillController {
    var onOpenTag: ((String) -> Void)?
    /// The pills' colour; the system accent unless the app sets one.
    var color: NSColor = .controlAccentColor {
        didSet {
            guard color != oldValue else { return }
            pillView.color = color
            tagsAreStale = true
            changed()
        }
    }

    private weak var textView: NSTextView?
    private let pillView = TagPillView()
    /// Every tag in the text, in order; found again only when it changes.
    private var tags: [InlineTags.Match] = []
    private var tagsAreStale = true
    /// The tags near the visible part, with their rects (text view coordinates).
    private var tagged: [(rects: [NSRect], name: String)] = []
    private var tinted: [NSTextRange] = []
    /// The part of the text view the pills were laid out for.
    private var covered: NSRect = .zero
    private var monitor: Any?
    private var pending = false

    func attach(to textView: NSTextView?) {
        NotificationCenter.default.removeObserver(self)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pillView.removeFromSuperview()
        self.textView = textView
        tagsAreStale = true
        guard let textView else { return }

        textView.addSubview(pillView)
        NotificationCenter.default.addObserver(self, selector: #selector(textChanged),
                                               name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(changed),
                                               name: NSView.frameDidChangeNotification, object: textView)
        textView.postsFrameChangedNotifications = true
        if let clip = textView.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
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

    @objc private func textChanged() {
        tagsAreStale = true
        changed()
    }

    /// Scrolling within the laid-out area needs nothing: the pills move
    /// with the text. Past it, the newly shown tags get theirs.
    @objc private func scrolled() {
        guard let textView, !covered.contains(textView.visibleRect) else { return }
        changed()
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

    /// Lays out pills only for tags in the part of the note TextKit has laid
    /// out around the visible part, so scrolling costs the same however long
    /// the note is.
    private func update() {
        guard let textView, let layout = textView.textLayoutManager,
              let content = layout.textContentManager else { return }
        if tagsAreStale {
            tags = InlineTags.matches(in: textView.string)
            tagsAreStale = false
            // Every tag is tinted when the text changes, before TextKit draws
            // the ones off screen: a tint added to text already drawn isn't
            // shown until it is drawn again.
            for range in tinted { layout.removeRenderingAttribute(.foregroundColor, for: range) }
            tinted = TagGeometry.textRanges(of: tags, in: layout)
            for range in tinted { layout.addRenderingAttribute(.foregroundColor, value: color, for: range) }
        }
        tagged = []
        let origin = textView.textContainerOrigin
        var area = textView.visibleRect
        let viewport = layout.textViewportLayoutController.viewportBounds
        if !viewport.isEmpty { area = area.union(viewport.offsetBy(dx: origin.x, dy: origin.y)) }
        area.origin.x = 0
        area.size.width = textView.bounds.width
        guard !tags.isEmpty, let visible = TagGeometry.characterRange(of: area, origin: origin, in: layout) else {
            covered = tags.isEmpty ? area : .zero
            pillView.pills = []
            return
        }
        let start = layout.documentRange.location
        var pills: [NSRect] = []
        for match in TagGeometry.tags(tags, in: visible) {
            guard let from = content.location(start, offsetBy: match.range.location),
                  let to = content.location(from, offsetBy: match.range.length),
                  let range = NSTextRange(location: from, end: to) else { continue }
            var rects: [NSRect] = []
            layout.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in
                rects.append(frame.offsetBy(dx: origin.x, dy: origin.y))
                return true
            }
            tagged.append((rects, match.name))
            pills += rects.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) }
        }
        covered = area
        pillView.frame = area
        pillView.pills = pills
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
    /// The tags' text bounds; each capsule pads its tag a little.
    var pills: [NSRect] = [] { didSet { shapes = Self.capsules(around: pills); needsDisplay = true } }
    var color: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    private var shapes: [NSRect] = []

    static let padding: CGFloat = 4
    /// Clear space kept between capsules that sit side by side.
    static let gap: CGFloat = 3

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        color.withAlphaComponent(0.18).setFill()
        for pill in shapes where pill.intersects(dirtyRect) {
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        }
    }

    /// Padded capsules; where neighbours on a line would touch (`#a #b`),
    /// both give way so `gap` stays between them.
    static func capsules(around rects: [NSRect]) -> [NSRect] {
        var shapes = rects.map { $0.insetBy(dx: -padding, dy: 1) }
        let order = shapes.indices.sorted { (shapes[$0].midY, shapes[$0].minX) < (shapes[$1].midY, shapes[$1].minX) }
        for (left, right) in zip(order, order.dropFirst())
        where abs(shapes[left].midY - shapes[right].midY) < 1 && shapes[right].minX - shapes[left].maxX < gap {
            let middle = (rects[left].maxX + rects[right].minX) / 2
            shapes[left].size.width = max(rects[left].width, middle - gap / 2 - shapes[left].minX)
            let maxX = shapes[right].maxX
            shapes[right].origin.x = min(rects[right].minX, middle + gap / 2)
            shapes[right].size.width = maxX - shapes[right].origin.x
        }
        return shapes
    }
}
#endif
