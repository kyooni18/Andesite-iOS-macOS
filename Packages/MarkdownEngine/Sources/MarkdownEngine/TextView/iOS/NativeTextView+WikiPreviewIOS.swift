#if os(iOS)
import UIKit


/// A preview of the note a `[[wiki link]]` points to, shown by the context
/// menu a long-press opens on the link.
extension NativeTextView: UIContextMenuInteractionDelegate {
    func installWikiLinkPreview() {
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    /// The wiki link under `point`: its target and the range it covers.
    private func wikiLink(at point: CGPoint) -> (target: String, range: NSRange)? {
        guard wikiLinkPreview != nil, let index = characterIndex(at: point) else { return nil }
        var range = NSRange(location: 0, length: 0)
        guard let target = textStorage.attribute(.link, at: index, effectiveRange: &range) as? String else { return nil }
        return (target, range)
    }

    private func rects(for range: NSRange) -> [CGRect] {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return [] }
        return selectionRects(for: textRange).map(\.rect).filter { !$0.isEmpty }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let link = wikiLink(at: location), let provide = wikiLinkPreview else { return nil }
        wikiPreviewRange = link.range
        return UIContextMenuConfiguration(identifier: link.target as NSString, previewProvider: { provide(link.target) },
                                          actionProvider: { [weak self] _ in
            UIMenu(children: [UIAction(title: "Open", image: UIImage(systemName: "arrow.up.right.square")) { _ in
                (self?.delegate as? NativeTextViewCoordinator)?.onLinkClick?(link.target)
            }])
        })
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let range = wikiPreviewRange else { return nil }
        let rects = rects(for: range)
        guard !rects.isEmpty else { return nil }
        return UITargetedPreview(view: self, parameters: UIPreviewParameters(textLineRects: rects.map(NSValue.init(cgRect:))))
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
                                animator: UIContextMenuInteractionCommitAnimating) {
        guard let target = configuration.identifier as? String else { return }
        animator.addCompletion { [weak self] in
            (self?.delegate as? NativeTextViewCoordinator)?.onLinkClick?(target)
        }
    }
}
#endif
