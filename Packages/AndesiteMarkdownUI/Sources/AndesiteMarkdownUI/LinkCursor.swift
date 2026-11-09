#if os(macOS)
import AppKit
import SwiftUI

/// Shows the pointing hand over links in the editor. The engine only does
/// that when the text is read-only; while editing, NSTextView sets the I-beam
/// on every mouse move, so this sets the hand right after it.
struct LinkCursor: NSViewRepresentable {
    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) {}

    final class MonitorView: NSView {
        nonisolated(unsafe) private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .flagsChanged]) { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved(event) }
                return event
            }
        }

        private func pointerMoved(_ event: NSEvent) {
            guard let window, event.window === window, let container = superview,
                  let textView = textView(under: event, in: window), textView.isDescendant(of: container),
                  isOverLink(event, in: textView) else { return }
            // After the text view has handled the move and set its I-beam.
            DispatchQueue.main.async { NSCursor.pointingHand.set() }
        }

        private func textView(under event: NSEvent, in window: NSWindow) -> NSTextView? {
            guard let content = window.contentView,
                  let hit = content.hitTest(content.convert(event.locationInWindow, from: nil)) else { return nil }
            var view: NSView? = hit
            while let current = view, !(current is NSTextView) { view = current.superview }
            return view as? NSTextView
        }

        private func isOverLink(_ event: NSEvent, in textView: NSTextView) -> Bool {
            guard let storage = textView.textStorage, storage.length > 0 else { return false }
            let screenPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
            let index = textView.characterIndex(for: screenPoint)
            guard index >= 0, index < storage.length,
                  storage.attribute(.link, at: index, effectiveRange: nil) != nil else { return false }
            // characterIndex(for:) returns the nearest character even past the
            // end of a line, so check the pointer is on that character.
            let rect = textView.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
            return rect.insetBy(dx: -1, dy: -1).contains(screenPoint)
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
#endif
