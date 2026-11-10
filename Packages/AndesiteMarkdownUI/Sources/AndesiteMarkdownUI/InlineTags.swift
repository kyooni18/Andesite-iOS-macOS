import Foundation

/// Finds Obsidian tags (`#tag`, `#nested/tag`) in Markdown text, the way
/// Obsidian recognises them: `#` at the start of a word, then letters,
/// digits, `_`, `-` and `/`, with at least one character that isn't a digit.
/// Tags in code (fenced blocks and inline `code`) and `#` inside words or
/// links (`a#b`, `x.com/#y`) don't count; a heading's `# ` never matches.
///
/// The editor asks on every keystroke, so this is one pass over the text's
/// UTF-16 code units, with no regular expression and no copies per line.
public enum InlineTags {
    public struct Match: Equatable, Sendable {
        /// The whole `#tag`, in UTF-16 units of the text.
        public let range: NSRange
        /// The tag without its `#`.
        public let name: String
    }

    public static func matches(in text: String) -> [Match] {
        guard text.utf8.contains(0x23) else { return [] }
        let source = Array(text.utf16)
        let code = codeRanges(in: source)
        var result: [Match] = []
        var codeIndex = 0
        var index = 0
        while index < source.count {
            guard source[index] == 0x23, !isBeforeTag(source, index) else { index += 1; continue }
            // The tag's characters: letters, numbers, `_`, `-` and `/`.
            var end = index + 1
            while end < source.count, let (scalar, width) = scalar(source, at: end), isTagScalar(scalar) { end += width }
            guard end > index + 1 else { index += 1; continue }
            let range = NSRange(location: index, length: end - index)
            index = end
            // Code ranges are sorted by where they start; skip those that end before this tag.
            while codeIndex < code.count, NSMaxRange(code[codeIndex]) <= range.location { codeIndex += 1 }
            if code[codeIndex...].prefix(while: { $0.location < NSMaxRange(range) })
                .contains(where: { NSIntersectionRange($0, range).length > 0 }) { continue }
            let name = String(utf16CodeUnits: Array(source[(range.location + 1)..<end]), count: end - range.location - 1)
            guard name.contains(where: { !$0.isNumber }) else { continue }
            result.append(Match(range: range, name: name))
        }
        return result
    }

    /// Whether the character before `index` keeps a `#` there from starting
    /// a tag: a letter, a number, or one of `_/#&:.`.
    private static func isBeforeTag(_ source: [UInt16], _ index: Int) -> Bool {
        guard index > 0 else { return false }
        var start = index - 1
        if UTF16.isTrailSurrogate(source[start]), start > 0, UTF16.isLeadSurrogate(source[start - 1]) { start -= 1 }
        guard let (scalar, _) = scalar(source, at: start) else { return false }
        switch scalar.value {
        case 0x5F, 0x2F, 0x23, 0x26, 0x3A, 0x2E: return true
        default: return isLetterOrNumber(scalar)
        }
    }

    private static func isTagScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x5F, 0x2D, 0x2F: return true
        default: return isLetterOrNumber(scalar)
        }
    }

    private static func isLetterOrNumber(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII {
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
        }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }

    /// The scalar at `index` and how many code units it takes (nil for a
    /// lone surrogate, which is neither a letter nor a number).
    private static func scalar(_ source: [UInt16], at index: Int) -> (Unicode.Scalar, Int)? {
        let unit = source[index]
        if UTF16.isLeadSurrogate(unit) {
            guard index + 1 < source.count, UTF16.isTrailSurrogate(source[index + 1]) else { return nil }
            return (UTF16.decode(UTF16.EncodedScalar([unit, source[index + 1]])), 2)
        }
        if UTF16.isTrailSurrogate(unit) { return nil }
        return Unicode.Scalar(unit).map { ($0, 1) }
    }

    /// Fenced code blocks (from a line starting with ``` or ~~~, after
    /// leading spaces, to the next line starting with the same three) and
    /// inline code spans (`` `x` `` within a line), sorted by start.
    private static func codeRanges(in source: [UInt16]) -> [NSRange] {
        var fences: [NSRange] = []
        var fenceStart: Int?
        var fenceMarker: UInt16 = 0
        var lineStart = 0
        while lineStart < source.count {
            var contentEnd = lineStart
            while contentEnd < source.count, !isLineBreak(source[contentEnd]) { contentEnd += 1 }
            var lineEnd = contentEnd
            if lineEnd < source.count {
                lineEnd += source[lineEnd] == 0x0D && lineEnd + 1 < source.count && source[lineEnd + 1] == 0x0A ? 2 : 1
            }
            var first = lineStart
            while first < contentEnd, isSpace(source[first]) { first += 1 }
            let marker: UInt16? = first + 2 < contentEnd && (source[first] == 0x60 || source[first] == 0x7E)
                && source[first + 1] == source[first] && source[first + 2] == source[first] ? source[first] : nil
            if let start = fenceStart {
                if marker == fenceMarker {
                    fences.append(NSRange(location: start, length: lineEnd - start))
                    fenceStart = nil
                }
            } else if let marker {
                fenceStart = lineStart
                fenceMarker = marker
            }
            lineStart = lineEnd
        }
        if let start = fenceStart { fences.append(NSRange(location: start, length: source.count - start)) }

        // `[^`\n]+` between two backticks, leftmost first, as the regex did.
        var spans: [NSRange] = []
        var index = 0
        while index < source.count {
            guard source[index] == 0x60 else { index += 1; continue }
            var end = index + 1
            while end < source.count, source[end] != 0x60, source[end] != 0x0A { end += 1 }
            if end < source.count, source[end] == 0x60, end > index + 1 {
                spans.append(NSRange(location: index, length: end + 1 - index))
                index = end + 1
            } else {
                index += 1
            }
        }
        return (fences + spans).sorted { $0.location < $1.location }
    }

    private static func isLineBreak(_ c: UInt16) -> Bool {
        c == 0x0A || c == 0x0D || c == 0x85 || c == 0x2028 || c == 0x2029
    }

    /// `CharacterSet.whitespaces`: tab and the space separators.
    private static func isSpace(_ c: UInt16) -> Bool {
        c == 0x20 || c == 0x09 || (c >= 0x80 && Unicode.Scalar(c)?.properties.generalCategory == .spaceSeparator)
    }
}
