#if os(macOS)
import AppKit
import MarkdownEngine
import SwiftUI

/// Finds the *local* editor instead of Segno's window-global first editor.
/// Multiple SegnoMarkdownEditor fields can coexist in a single SwiftUI window.
struct MarkdownEditorAccessBridge: NSViewRepresentable {
    let access: MarkdownEditorAccess
    let onOpenTag: ((String) -> Void)?
    let navigator: MarkdownEditorNavigator?
    let onCodeBlocksChange: ([CodeBlockPresentation]) -> Void
    let onCodeBlockScroll: (CGPoint) -> Void

    func makeNSView(context: Context) -> MarkdownEditorAccessBridgeView {
        access.onCodeBlocksChange = onCodeBlocksChange
        access.onCodeBlockScroll = onCodeBlockScroll
        access.tagPills.onOpenTag = onOpenTag
        access.navigator = navigator
        access.tagPills.color = context.environment.markdownAccentColor.map(NSColor.init) ?? .controlAccentColor
        return MarkdownEditorAccessBridgeView(access: access)
    }

    func updateNSView(_ nsView: MarkdownEditorAccessBridgeView, context: Context) {
        access.onCodeBlocksChange = onCodeBlocksChange
        access.onCodeBlockScroll = onCodeBlockScroll
        access.tagPills.onOpenTag = onOpenTag
        access.navigator = navigator
        access.tagPills.color = context.environment.markdownAccentColor.map(NSColor.init) ?? .controlAccentColor
        nsView.access = access
        nsView.scheduleResolve()
    }
}

@MainActor
final class MarkdownEditorAccessBridgeView: NSView {
    weak var access: MarkdownEditorAccess?
    private var resolveGeneration = 0

    init(access: MarkdownEditorAccess) {
        self.access = access
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            access?.textView = nil
        } else {
            scheduleResolve()
        }
    }

    override func layout() {
        super.layout()
        if access?.textView == nil { scheduleResolve() }
    }

    func scheduleResolve() {
        resolveGeneration &+= 1
        resolve(generation: resolveGeneration, retriesRemaining: 12)
    }

    private func resolve(generation: Int, retriesRemaining: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.resolveGeneration == generation else { return }
            if let editor = self.nearestMarkdownEditor() {
                self.access?.textView = editor
                return
            }
            guard retriesRemaining > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.resolve(generation: generation, retriesRemaining: retriesRemaining - 1)
            }
        }
    }

    private func nearestMarkdownEditor() -> NSTextView? {
        guard let content = window?.contentView else { return nil }
        let candidates = content.allMarkdownEditors
        guard !candidates.isEmpty else { return nil }

        // The bridge fills the wrapper's background. Compare views in the
        // same window coordinate system, not in unrelated local coordinates.
        let anchor = convert(bounds, to: nil)
        let point = NSPoint(x: anchor.midX, y: anchor.midY)
        return candidates.min { a, b in
            Self.distance(to: a, point: point) < Self.distance(to: b, point: point)
        }
    }

    private static func distance(to textView: NSTextView, point: NSPoint) -> CGFloat {
        let scrollView = textView.enclosingScrollView ?? textView
        let frame = scrollView.convert(scrollView.bounds, to: nil)
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }
}

private extension NSView {
    var allMarkdownEditors: [NSTextView] {
        var found: [NSTextView] = []
        if let view = self as? NSTextView,
           view.delegate is NativeTextViewCoordinator {
            found.append(view)
        }
        for child in subviews { found.append(contentsOf: child.allMarkdownEditors) }
        return found
    }
}
#endif
