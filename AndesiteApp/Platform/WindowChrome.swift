#if os(macOS)
import AppKit
import SwiftUI

/// A window whose content fills it top to bottom (no toolbar, transparent
/// title bar), with the window controls placed at the usual inset and
/// centred in the app's own title-bar row (the sidebar header and tab
/// strip, `rowHeight` tall). A toolbar would push the content below it.
struct WindowChrome: NSViewRepresentable {
    var rowHeight: CGFloat
    /// The controls' centre line, from the top of the window.
    var centerY: CGFloat
    var leadingInset: CGFloat

    func makeNSView(context: Context) -> ChromeView {
        ChromeView(rowHeight: rowHeight, centerY: centerY, leadingInset: leadingInset)
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.rowHeight = rowHeight
        view.centerY = centerY
        view.placeWindowControls()
    }

    final class ChromeView: NSView {
        var rowHeight: CGFloat
        var centerY: CGFloat
        let leadingInset: CGFloat
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
        private var titleObservation: NSKeyValueObservation?

        init(rowHeight: CGFloat, centerY: CGFloat, leadingInset: CGFloat) {
            self.rowHeight = rowHeight
            self.centerY = centerY
            self.leadingInset = leadingInset
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            window.toolbar = nil
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            // AppKit puts the controls back on these; move them again.
            for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                         NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.placeWindowControls() }
                })
            }
            // A new title (opening a document) lays the title bar out again,
            // which puts the controls back too.
            titleObservation = window.observe(\.title) { [weak self] _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.placeWindowControls() } }
            }
            DispatchQueue.main.async { self.placeWindowControls() }
        }

        /// Makes the title bar `rowHeight` tall and centres the controls on `centerY`.
        func placeWindowControls() {
            guard let window, !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let titlebar = close.superview, let container = titlebar.superview else { return }
            var frame = container.frame
            frame.size.height = rowHeight
            frame.origin.y = window.frame.height - rowHeight
            container.frame = frame
            titlebar.frame = NSRect(origin: .zero, size: frame.size)
            let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            for (index, kind) in kinds.enumerated() {
                guard let button = window.standardWindowButton(kind) else { continue }
                let spacing = button.frame.width + 7
                button.setFrameOrigin(NSPoint(x: leadingInset + CGFloat(index) * spacing,
                                              // The title bar is not flipped: y counts from its bottom.
                                              y: rowHeight - centerY - button.frame.height / 2))
            }
        }

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }
    }
}
#endif
