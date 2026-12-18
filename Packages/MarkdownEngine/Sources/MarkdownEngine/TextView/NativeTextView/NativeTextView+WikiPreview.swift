#if os(macOS)
import AppKit

/// A preview of the note a `[[wiki link]]` points to, shown in a popover
/// when the pointer rests on the link.
extension NativeTextView {
    private static let previewDelay: TimeInterval = 0.5

    func updateWikiLinkPreview(for event: NSEvent) {
        guard wikiLinkPreview != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        // A wiki link's `.link` value is its target; a web link's is a URL.
        guard let target = attributes(at: point)?[.link] as? String else {
            hideWikiLinkPreview()
            return
        }
        if target == wikiPreviewTarget { return }
        hideWikiLinkPreview()
        wikiPreviewTarget = target
        let work = DispatchWorkItem { [weak self] in
            // The editor may have left the window meanwhile (the link was
            // opened in a new tab); NSPopover throws for a view with no window.
            guard let self, self.wikiPreviewTarget == target, self.window != nil,
                  self.visibleRect.contains(point),
                  let controller = self.wikiLinkPreview?(target) else { return }
            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = false
            popover.contentViewController = controller
            popover.show(relativeTo: CGRect(x: point.x - 1, y: point.y - 8, width: 2, height: 16),
                         of: self, preferredEdge: .maxY)
            self.wikiPreviewPopover = popover
        }
        wikiPreviewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.previewDelay, execute: work)
    }

    func hideWikiLinkPreview() {
        wikiPreviewWork?.cancel()
        wikiPreviewWork = nil
        wikiPreviewTarget = nil
        wikiPreviewPopover?.close()
        wikiPreviewPopover = nil
    }
}
#endif
