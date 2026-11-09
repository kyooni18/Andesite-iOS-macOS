#if os(iOS)
import UIKit

/// The look of the iOS editor: fonts, colours and spacing.
struct MarkdownStyle: Equatable {
    var fontName: String
    var fontSize: CGFloat
    var codeFontName: String
    var tint: UIColor

    /// The body font, scaled for Dynamic Type.
    func bodyFont(for traits: UITraitCollection) -> UIFont {
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: fontSize, compatibleWith: traits)
        if let font = UIFont(name: fontName, size: size) { return font }
        return .systemFont(ofSize: size)
    }

    func codeFont(for traits: UITraitCollection) -> UIFont {
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: fontSize * 0.9, compatibleWith: traits)
        if let font = UIFont(name: codeFontName, size: size) { return font }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

/// Paints highlighter tokens onto the text storage as attributes only;
/// the characters are never touched.
struct MarkdownStyler {
    let style: MarkdownStyle
    let traits: UITraitCollection

    /// Attributes an unstyled run has (and new typing starts with).
    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: style.bodyFont(for: traits), .foregroundColor: UIColor.label, .paragraphStyle: paragraph]
    }

    private var paragraph: NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.paragraphSpacing = 2
        return paragraph
    }

    /// Restyles the whole lines `range` touches.
    func apply(to storage: NSTextStorage, range: NSRange, blocks: MarkdownBlocks) {
        let text = storage.string as NSString
        guard text.length > 0 else { return }
        let lines = text.lineRange(for: NSRange(location: min(range.location, text.length),
                                                length: min(range.length, text.length - min(range.location, text.length))))
        let tokens = MarkdownHighlighter.tokens(in: text, range: lines, blocks: blocks)
        let body = style.bodyFont(for: traits)
        let code = style.codeFont(for: traits)
        let dim = UIColor.tertiaryLabel
        let secondary = UIColor.secondaryLabel
        let tint = style.tint

        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: lines)

        func clip(_ r: NSRange) -> NSRange? {
            let i = NSIntersectionRange(r, lines)
            return i.length > 0 ? i : nil
        }
        func set(_ key: NSAttributedString.Key, _ value: Any, _ r: NSRange) {
            if let r = clip(r) { storage.addAttribute(key, value: value, range: r) }
        }
        /// Adds a trait to whatever font each part of `r` already has.
        func addTraits(_ traits: UIFontDescriptor.SymbolicTraits, _ r: NSRange, weight: UIFont.Weight? = nil) {
            guard let r = clip(r) else { return }
            storage.enumerateAttribute(.font, in: r) { value, sub, _ in
                let font = (value as? UIFont) ?? body
                let combined = font.fontDescriptor.symbolicTraits.union(traits)
                let descriptor = font.fontDescriptor.withSymbolicTraits(combined) ?? font.fontDescriptor
                storage.addAttribute(.font, value: UIFont(descriptor: descriptor, size: font.pointSize), range: sub)
            }
        }

        // Order matters: block looks first, then inline, then syntax dimming.
        for token in tokens {
            switch token.kind {
            case .frontmatter:
                set(.font, code, token.range)
                set(.foregroundColor, secondary, token.range)
            case .codeBlock:
                set(.font, code, token.range)
                set(.backgroundColor, UIColor.secondarySystemFill.withAlphaComponent(0.35), token.range)
            case .heading(let level):
                let scale: [CGFloat] = [1.6, 1.38, 1.22, 1.1, 1.04, 1.0]
                let size = body.pointSize * scale[min(max(level, 1), 6) - 1]
                let descriptor = body.fontDescriptor.withSymbolicTraits(.traitBold) ?? body.fontDescriptor
                set(.font, UIFont(descriptor: descriptor, size: size), token.range)
            case .quote:
                set(.foregroundColor, secondary, token.range)
            case .horizontalRule:
                set(.foregroundColor, dim, token.range)
            default: break
            }
        }
        for token in tokens {
            switch token.kind {
            case .bold: addTraits(.traitBold, token.range)
            case .italic: addTraits(.traitItalic, token.range)
            case .strikethrough:
                set(.strikethroughStyle, NSUnderlineStyle.single.rawValue, token.range)
                set(.foregroundColor, secondary, token.range)
            case .highlight:
                set(.backgroundColor, UIColor.systemYellow.withAlphaComponent(0.3), token.range)
            case .inlineCode:
                set(.font, code, token.range)
                set(.backgroundColor, UIColor.secondarySystemFill.withAlphaComponent(0.5), token.range)
            case .link, .wikiLink, .url:
                set(.foregroundColor, tint, token.range)
            case .embed:
                set(.foregroundColor, tint, token.range)
                addTraits(.traitItalic, token.range)
            case .tag:
                set(.foregroundColor, tint, token.range)
                set(.backgroundColor, tint.withAlphaComponent(0.12), token.range)
            case .linkDestination, .blockReference, .comment, .frontmatterDelimiter:
                set(.foregroundColor, dim, token.range)
            case .frontmatterKey:
                set(.foregroundColor, tint, token.range)
            case .listMarker, .quoteMarker:
                set(.foregroundColor, tint, token.range)
            case .taskMarker:
                set(.foregroundColor, tint, token.range)
                set(.font, code, token.range)
            case .taskDone:
                set(.foregroundColor, secondary, token.range)
                set(.strikethroughStyle, NSUnderlineStyle.single.rawValue, token.range)
            case .codeFence:
                set(.foregroundColor, dim, token.range)
            default: break
            }
            if let target = token.target { set(.andesiteLink, LinkBox(target), token.range) }
        }
        for token in tokens where token.kind == .syntax {
            set(.foregroundColor, dim, token.range)
        }
        storage.endEditing()
    }
}

extension NSAttributedString.Key {
    /// Where a run of text leads when tapped (a `LinkBox`).
    static let andesiteLink = NSAttributedString.Key("AndesiteLinkTarget")
}

/// A link target as an attribute value (an object, so attribute runs compare cheaply).
final class LinkBox: NSObject {
    let target: MarkdownLinkTarget
    init(_ target: MarkdownLinkTarget) { self.target = target }
    override func isEqual(_ object: Any?) -> Bool { (object as? LinkBox)?.target == target }
    override var hash: Int { target.hashValue }
}
#endif
