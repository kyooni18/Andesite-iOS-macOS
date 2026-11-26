#if os(iOS)
import UIKit

public extension UITextView {
    /// Room kept between the caret and the visible edges when following it:
    /// UIKit only scrolls the caret just into view, which leaves the line
    /// being typed flush against a keyboard toolbar.
    static let caretComfortMargins = (top: CGFloat(12), bottom: CGFloat(64))

    /// Scrolls just enough that the caret has `caretComfortMargins` of room
    /// inside the visible area (the bounds less the adjusted insets). Does
    /// nothing unless editing, or if the caret already has the room.
    func keepCaretComfortablyVisible(animated: Bool = true) {
        guard isFirstResponder, let range = selectedTextRange else { return }
        let caret = caretRect(for: range.end)
        guard !caret.isNull, !caret.isInfinite, caret.height > 0 else { return }
        let margins = Self.caretComfortMargins
        let insets = adjustedContentInset
        let visibleHeight = bounds.height - insets.top - insets.bottom
        // Too short to give room on both sides (a tiny window): leave UIKit's choice.
        guard visibleHeight > caret.height + margins.top + margins.bottom else { return }
        let visibleTop = contentOffset.y + insets.top
        let visibleBottom = contentOffset.y + bounds.height - insets.bottom
        var y = contentOffset.y
        if caret.maxY + margins.bottom > visibleBottom {
            y += caret.maxY + margins.bottom - visibleBottom
        } else if caret.minY - margins.top < visibleTop {
            y -= visibleTop - (caret.minY - margins.top)
        } else {
            return
        }
        let minY = -insets.top
        let maxY = max(minY, contentSize.height - bounds.height + insets.bottom)
        y = min(max(y, minY), maxY)
        guard abs(y - contentOffset.y) > 0.5 else { return }
        setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: animated)
    }
}
#endif
