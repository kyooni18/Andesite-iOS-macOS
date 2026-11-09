import SwiftUI
import AndesiteCore
import UIKit

/// Turns touch, pointer and trackpad input over a graph into
/// `GraphSession` calls (the iOS counterpart of the Mac's input layer):
/// drag to pan, pinch to zoom, tap a node to select it (its links light
/// up), double-tap a node to open it (or empty space to zoom to fit), and
/// long-press a node to pick it up and drag it.
struct GraphInteractionLayer: UIViewRepresentable {
    let session: GraphSession
    /// Called with a node to open; the flag (new tab) is always false here.
    let open: (GraphData.Node, Bool) -> Void

    func makeUIView(context: Context) -> GraphTouchView {
        let view = GraphTouchView()
        view.session = session
        view.open = open
        return view
    }

    func updateUIView(_ view: GraphTouchView, context: Context) {
        view.session = session
        view.open = open
    }
}

final class GraphTouchView: UIView, UIGestureRecognizerDelegate, SidebarSwipeExempt {
    var session: GraphSession?
    var open: ((GraphData.Node, Bool) -> Void)?
    private var lastPan: CGPoint = .zero
    private var lastPinch: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 2
        pan.allowedScrollTypesMask = .continuous
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.require(toFail: doubleTap)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0.3
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        for recognizer in [pan, pinch, doubleTap, tap, press, hover] as [UIGestureRecognizer] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
        pan.require(toFail: press)
        addInteraction(UIPointerInteraction(delegate: nil))
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // Pan and pinch together: zoom while moving two fingers.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (recognizer is UIPanGestureRecognizer && other is UIPinchGestureRecognizer)
            || (recognizer is UIPinchGestureRecognizer && other is UIPanGestureRecognizer)
    }

    /// A long press only starts on a node; elsewhere a drag pans at once.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer is UILongPressGestureRecognizer {
            return session?.node(at: recognizer.location(in: self)) != nil
        }
        return true
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard let session else { return }
        let translation = recognizer.translation(in: self)
        switch recognizer.state {
        case .began:
            lastPan = translation
        case .changed:
            session.pan(by: CGSize(width: translation.x - lastPan.x, height: translation.y - lastPan.y))
            lastPan = translation
        default:
            lastPan = .zero
        }
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard let session else { return }
        switch recognizer.state {
        case .began:
            lastPinch = recognizer.scale
        case .changed:
            let factor = recognizer.scale / max(lastPinch, 0.0001)
            session.zoom(by: factor, around: recognizer.location(in: self))
            lastPinch = recognizer.scale
        default:
            lastPinch = 1
        }
    }

    /// Selects the node under the finger (or clears the selection).
    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let session else { return }
        let point = recognizer.location(in: self)
        if session.node(at: point) != nil {
            session.hover(at: point)
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            session.hover(at: nil)
        }
    }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        guard let session else { return }
        let point = recognizer.location(in: self)
        if let index = session.node(at: point), let node = session.node(index) {
            open?(node, false)
        } else {
            session.zoomToFit()
        }
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        guard let session else { return }
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            if session.beginDrag(at: point) {
                session.hover(at: point)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        case .changed:
            session.drag(to: point)
        default:
            session.endDrag()
        }
    }

    /// A pointer (iPad trackpad or mouse) highlights like on the Mac.
    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        guard let session else { return }
        switch recognizer.state {
        case .began, .changed: session.hover(at: recognizer.location(in: self))
        default: break
        }
    }
}
