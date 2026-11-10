#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// What the tag pills on both platforms share: which tags are near the
/// visible part of the note, so only those are measured and tinted.
@MainActor
enum TagGeometry {
    /// The characters of the text that lie in `area` (text view
    /// coordinates; `origin` is the text container's origin in them), as far
    /// as TextKit has laid them out.
    static func characterRange(of area: CGRect, origin: CGPoint, in layout: NSTextLayoutManager) -> NSRange? {
        let document = layout.documentRange
        let top = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, area.minY - origin.y)))
        let bottom = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, area.maxY - origin.y)))
        let start = top.map { layout.offset(from: document.location, to: $0.rangeInElement.location) } ?? 0
        let end: Int
        if let bottom {
            end = layout.offset(from: document.location, to: bottom.rangeInElement.endLocation)
        } else if let viewport = layout.textViewportLayoutController.viewportRange {
            end = layout.offset(from: document.location, to: viewport.endLocation)
        } else {
            return nil
        }
        guard start != NSNotFound, end != NSNotFound, end >= start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// Each tag's range in the layout's text.
    static func textRanges(of tags: [InlineTags.Match], in layout: NSTextLayoutManager) -> [NSTextRange] {
        guard let content = layout.textContentManager else { return [] }
        let start = layout.documentRange.location
        return tags.compactMap { match in
            guard let from = content.location(start, offsetBy: match.range.location),
                  let to = content.location(from, offsetBy: match.range.length) else { return nil }
            return NSTextRange(location: from, end: to)
        }
    }

    /// The tags (sorted by location) that overlap `range`.
    static func tags(_ tags: [InlineTags.Match], in range: NSRange) -> ArraySlice<InlineTags.Match> {
        var low = 0, high = tags.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(tags[middle].range) <= range.location { low = middle + 1 } else { high = middle }
        }
        return tags[low...].prefix { $0.range.location < NSMaxRange(range) }
    }
}
