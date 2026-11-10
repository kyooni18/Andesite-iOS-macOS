// Adapted from Yeet-iOS's SidebarWindowGestureBridge: a pan on the window
// that opens the sidebar drawer from the leading edge, following the finger,
// and closes it from either pane. Horizontal scroll views (the tab
// strip) keep their own swipes.
import SwiftUI
import UIKit

struct SidebarGestureBridge: UIViewRepresentable {
    let isEnabled: Bool
    let isOpen: Bool
    let width: CGFloat
    let onProgress: (CGFloat) -> Void
    let onEnd: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            isOpen: isOpen,
            width: width,
            onProgress: onProgress,
            onEnd: onEnd
        )
    }

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AttachmentView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.isOpen = isOpen
        context.coordinator.width = max(width, 1)
        context.coordinator.onProgress = onProgress
        context.coordinator.onEnd = onEnd

        if isEnabled {
            context.coordinator.attach(to: uiView.window)
        } else {
            context.coordinator.detach()
        }
    }

    static func dismantleUIView(_ uiView: AttachmentView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AttachmentView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard coordinator?.isEnabled == true else { return }
            coordinator?.attach(to: window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var isOpen: Bool
        var width: CGFloat
        var onProgress: (CGFloat) -> Void
        var onEnd: (Bool) -> Void

        private weak var hostWindow: UIWindow?
        private weak var panRecognizer: UIPanGestureRecognizer?
        private var currentProgress: CGFloat?
        private var gestureStartProgress: CGFloat?
        private let snapFeedback = UIImpactFeedbackGenerator(style: .light)

        init(
            isEnabled: Bool,
            isOpen: Bool,
            width: CGFloat,
            onProgress: @escaping (CGFloat) -> Void,
            onEnd: @escaping (Bool) -> Void
        ) {
            self.isEnabled = isEnabled
            self.isOpen = isOpen
            self.width = max(width, 1)
            self.onProgress = onProgress
            self.onEnd = onEnd
        }

        func attach(to window: UIWindow?) {
            guard isEnabled, let window else { return }
            guard hostWindow !== window else { return }

            detach()

            let pan = UIPanGestureRecognizer(
                target: self,
                action: #selector(handlePan(_:))
            )
            // Once the drawer owns a drag, its release must not become an
            // editor tap (even when it snaps back to the starting position).
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            window.addGestureRecognizer(pan)

            hostWindow = window
            panRecognizer = pan
        }

        func detach() {
            if let panRecognizer {
                panRecognizer.view?.removeGestureRecognizer(panRecognizer)
            }
            panRecognizer = nil
            hostWindow = nil
            currentProgress = nil
            gestureStartProgress = nil
        }

        @objc
        private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                gestureStartProgress = isOpen ? 1 : 0
                snapFeedback.prepare()
                hostWindow?.endEditing(true)
                publishProgress(for: recognizer)

            case .changed:
                publishProgress(for: recognizer)

            case .ended:
                let progress = publishProgress(for: recognizer)
                let target = SidebarSnap.opens(progress: progress,
                    velocity: recognizer.velocity(in: recognizer.view).x, width: width)
                currentProgress = nil
                gestureStartProgress = nil
                snapFeedback.impactOccurred(intensity: 0.65)
                onEnd(target)

            case .cancelled, .failed:
                currentProgress = nil
                gestureStartProgress = nil
                onEnd(isOpen)

            default:
                break
            }
        }

        @discardableResult
        private func publishProgress(for recognizer: UIPanGestureRecognizer) -> CGFloat {
            let startProgress = gestureStartProgress ?? (isOpen ? 1 : 0)
            let translation = recognizer.translation(in: recognizer.view).x / max(width, 1)
            let progress = min(1, max(0, startProgress + translation))

            if currentProgress == nil || abs((currentProgress ?? progress) - progress) > 0.001 {
                currentProgress = progress
                onProgress(progress)
            }

            return progress
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard isEnabled else { return false }
            // Both directions cover the sidebar and the shifted editor. Native
            // controls retain taps and vertical scrolling; only a deliberate
            // horizontal pan starts this recognizer.
            return !touchBeginsInsideHorizontalScrollView(touch)
        }

        private func touchBeginsInsideHorizontalScrollView(_ touch: UITouch) -> Bool {
            var view: UIView? = touch.view
            while let current = view {
                // Views whose own drags move things (the graph).
                if current is SidebarSwipeExempt { return true }
                if let scrollView = current as? UIScrollView {
                    let horizontallyScrollable =
                        scrollView.alwaysBounceHorizontal
                        || scrollView.contentSize.width > scrollView.bounds.width + 1
                    let primarilyHorizontal =
                        !scrollView.alwaysBounceVertical
                        || scrollView.contentSize.width > scrollView.contentSize.height

                    if horizontallyScrollable && primarilyHorizontal {
                        return true
                    }
                }
                view = current.superview
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled else { return false }
            guard gestureRecognizer === panRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return true
            }

            let velocity = pan.velocity(in: pan.view)
            let isHorizontal = abs(velocity.x) > abs(velocity.y) * 1.15
            guard isHorizontal else { return false }

            return isOpen ? velocity.x < 0 : velocity.x > 0
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Text views may allow simultaneous taps from their own delegate.
            // A failure dependency prevents those taps from focusing the editor
            // after a recognized drag; ordinary taps proceed when the pan fails.
            gestureRecognizer === panRecognizer && otherGestureRecognizer is UITapGestureRecognizer
        }
    }
}

/// A view whose horizontal drags are its own (the graph pans), so a swipe
/// that starts on it never opens the sidebar.
protocol SidebarSwipeExempt: UIView {}
