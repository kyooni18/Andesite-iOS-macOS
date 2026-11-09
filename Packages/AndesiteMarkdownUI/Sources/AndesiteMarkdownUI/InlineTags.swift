import Foundation

/// Finds Obsidian tags (`#tag`, `#nested/tag`) in Markdown text, the way
/// Obsidian recognises them: `#` at the start of a word, then letters,
/// digits, `_`, `-` and `/`, with at least one character that isn't a digit.
/// Tags in code (fenced blocks and inline `code`) and `#` inside words or
/// links (`a#b`, `x.com/#y`) don't count; a heading's `# ` never matches.
public enum InlineTags {
    public struct Match: Equatable, Sendable {
        /// The whole `#tag`, in UTF-16 units of the text.
        public let range: NSRange
        /// The tag without its `#`.
        public let name: String
    }

    public static func matches(in text: String) -> [Match] {
        guard text.contains("#") else { return [] }
        let source = text as NSString
        let code = codeRanges(in: source)
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { result in
            let range = result.range
            guard !code.contains(where: { NSIntersectionRange($0, range).length > 0 }) else { return nil }
            let name = source.substring(with: result.range(at: 1))
            guard name.contains(where: { !$0.isNumber }) else { return nil }
            return Match(range: range, name: name)
        }
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_/#&:.])#([\p{L}\p{N}_\-/]+)"#)

    /// Fenced code blocks and inline code spans.
    private static func codeRanges(in source: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var fenceStart: Int?
        var fenceMarker = ""
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length),
                                   options: [.byLines, .substringNotRequired]) { _, lineRange, enclosing, _ in
            let line = source.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
            if let start = fenceStart {
                if line.hasPrefix(fenceMarker) {
                    ranges.append(NSRange(location: start, length: NSMaxRange(enclosing) - start))
                    fenceStart = nil
                }
            } else if line.hasPrefix("```") || line.hasPrefix("~~~") {
                fenceStart = lineRange.location
                fenceMarker = String(line.prefix(3))
            }
        }
        if let start = fenceStart { ranges.append(NSRange(location: start, length: source.length - start)) }
        for match in inlineCode.matches(in: source as String, range: NSRange(location: 0, length: source.length)) {
            ranges.append(match.range)
        }
        return ranges
    }

    private static let inlineCode = try! NSRegularExpression(pattern: "`[^`\n]+`")
}
