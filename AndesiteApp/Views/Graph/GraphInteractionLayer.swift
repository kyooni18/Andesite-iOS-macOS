import SwiftUI
import AppKit

/// Turns mouse and trackpad input over a graph into `GraphSession` calls:
/// hover, drag a node, drag the background to pan, two-finger scroll to
/// pan, pinch (or a mouse wheel, or ⌘-scroll) to zoom, click a node to open it.
struct GraphInteractionLayer: NSViewRepresentable {
    let session: GraphSession
    /// Called with a clicked node, and whether ⌘ was held.
    let open: (GraphData.Node, Bool) -> Void

    func makeNSView(context: Context) -> GraphInputView {
        let view = GraphInputView()
        view.session = session
        view.open = open
        return view
    }

    func updateNSView(_ view: GraphInputView, context: Context) {
        view.session = session
        view.open = open
    }
}

final class GraphInputView: NSView {
    var session: GraphSession?
    var open: ((GraphData.Node, Bool) -> Void)?
    private var downPoint: CGPoint?
    private var lastPoint: CGPoint?
    private var draggingNode = false
    private var moved = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseMoved(with event: NSEvent) {
        guard let session else { return }
        session.hover(at: location(event))
        (session.hovered == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
    }

    override func mouseExited(with event: NSEvent) {
        session?.hover(at: nil)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = location(event)
        downPoint = point
        lastPoint = point
        moved = false
        draggingNode = session?.beginDrag(at: point) ?? false
        if !draggingNode { NSCursor.closedHand.set() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session, let downPoint, let lastPoint else { return }
        let point = location(event)
        if hypot(point.x - downPoint.x, point.y - downPoint.y) > 3 { moved = true }
        if draggingNode {
            session.drag(to: point)
        } else {
            session.pan(by: CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y))
        }
        self.lastPoint = point
    }

    override func mouseUp(with event: NSEvent) {
        guard let session else { return }
        let point = location(event)
        if draggingNode {
            if !moved, let index = session.node(at: point), let node = session.node(index) {
                open?(node, event.modifierFlags.contains(.command))
            }
            session.endDrag()
        }
        draggingNode = false
        downPoint = nil
        lastPoint = nil
        (session.node(at: point) == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
    }

    override func scrollWheel(with event: NSEvent) {
        guard let session else { return }
        let point = location(event)
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            session.pan(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
        } else {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
            session.zoom(by: exp(delta), around: point)
        }
        session.hover(at: point)
    }

    override func magnify(with event: NSEvent) {
        session?.zoom(by: 1 + event.magnification, around: location(event))
    }

    override func smartMagnify(with event: NSEvent) {
        session?.zoomToFit()
    }
}
