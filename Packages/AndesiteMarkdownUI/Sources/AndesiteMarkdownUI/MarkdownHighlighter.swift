import Foundation

/// What a run of Markdown source is, for styling. The highlighter only
/// reports ranges; it never changes the text, so the source stays exactly
/// as written.
public enum MarkdownTokenKind: Hashable, Sendable {
    /// The whole heading line, 1 to 6.
    case heading(Int)
    case bold, italic, strikethrough, highlight
    case inlineCode
    /// A fenced code block's body lines.
    case codeBlock
    /// The ``` / ~~~ lines of a fenced block, with the language.
    case codeFence
    /// `[text](url)`: the text; the URL part is `linkDestination`.
    case link, linkDestination
    /// `[[target|alias]]`, `![[embed]]`.
    case wikiLink, embed
    case tag
    /// `^block-id` at the end of a line.
    case blockReference
    case url
    case listMarker
    case taskMarker
    /// A completed task's text.
    case taskDone
    /// A `>` line, and its markers.
    case quote, quoteMarker
    /// The YAML block at the top of a note, its `---` lines and its keys.
    case frontmatter, frontmatterDelimiter, frontmatterKey
    case horizontalRule
    /// `%% comment %%`.
    case comment
    /// Punctuation that is part of the syntax (`**`, `[[`, `#`), shown dimmed.
    case syntax
}

public struct MarkdownToken: Equatable, Sendable {
    /// In UTF-16 units of the text.
    public var range: NSRange
    public var kind: MarkdownTokenKind
    /// For links, wiki links, embeds, tags and URLs: where they lead.
    public var target: MarkdownLinkTarget?

    public init(range: NSRange, kind: MarkdownTokenKind, target: MarkdownLinkTarget? = nil) {
        self.range = range
        self.kind = kind
        self.target = target
    }
}

/// Where a tapped link leads.
public enum MarkdownLinkTarget: Hashable, Sendable {
    /// A `[[wiki link]]`'s inside, as written (`Note#Heading|alias`).
    case wikiLink(String)
    /// An `![[embed]]`'s inside, as written.
    case embed(String)
    /// A tag without its `#`.
    case tag(String)
    case url(URL)
}

/// The parts of a note that change how every line in them reads: the
/// frontmatter and the fenced code blocks. Cheap to find (one pass over the
/// text), so the editor finds them again after each edit and restyles
/// only the edited lines unless they moved.
public struct MarkdownBlocks: Equatable, Sendable {
    /// From the opening `---` to the end of the closing one's line.
    public var frontmatter: NSRange?
    /// Each fenced block from its opening line to the end of its closing
    /// line (or of the text, when it is never closed).
    public var codeBlocks: [NSRange] = []

    public init(frontmatter: NSRange? = nil, codeBlocks: [NSRange] = []) {
        self.frontmatter = frontmatter
        self.codeBlocks = codeBlocks
    }

    /// All block ranges, for comparing before and after an edit.
    var all: [NSRange] { (frontmatter.map { [$0] } ?? []) + codeBlocks }
}

public enum MarkdownHighlighter {
    // MARK: Blocks

    public static func blocks(in text: NSString) -> MarkdownBlocks {
        var blocks = MarkdownBlocks()
        let length = text.length
        guard length > 0 else { return blocks }
        var lineStart = 0
        var lineIndex = 0
        var inFrontmatter = false
        var fence: (char: unichar, count: Int, start: Int)?
        // Reading through a buffer is much faster than character(at:).
        let chunk = 4096
        var buffer = [unichar](repeating: 0, count: chunk)
        var bufferStart = -chunk
        func char(_ index: Int) -> unichar {
            if index < bufferStart || index >= bufferStart + chunk {
                bufferStart = index
                let count = min(chunk, length - index)
                buffer.withUnsafeMutableBufferPointer {
                    text.getCharacters($0.baseAddress!, range: NSRange(location: index, length: count))
                }
            }
            return buffer[index - bufferStart]
        }
        while lineStart < length {
            // The line's end, without its line break.
            var end = lineStart
            while end < length, char(end) != 0x0A, char(end) != 0x0D { end += 1 }
            var next = end
            if next < length, char(next) == 0x0D { next += 1 }
            if next < length, char(next) == 0x0A { next += 1 }
            if next == end { next = length }

            if lineIndex == 0, isDelimiter(char, lineStart, end, "-") {
                inFrontmatter = true
            } else if inFrontmatter {
                if isDelimiter(char, lineStart, end, "-") || isDelimiter(char, lineStart, end, ".") {
                    blocks.frontmatter = NSRange(location: 0, length: next)
                    inFrontmatter = false
                }
            } else {
                var indent = 0
                while lineStart + indent < end, char(lineStart + indent) == 0x20 { indent += 1 }
                let body = lineStart + indent
                var marker: unichar = 0, count = 0
                if indent <= 3, body < end, char(body) == 0x60 || char(body) == 0x7E {
                    marker = char(body)
                    while body + count < end, char(body + count) == marker { count += 1 }
                }
                if let open = fence {
                    if marker == open.char, count >= open.count {
                        var onlySpace = true
                        for i in (body + count)..<end where char(i) != 0x20 && char(i) != 0x09 { onlySpace = false; break }
                        if onlySpace {
                            blocks.codeBlocks.append(NSRange(location: open.start, length: next - open.start))
                            fence = nil
                        }
                    }
                } else if count >= 3 {
                    // A backtick fence's info string can't contain backticks.
                    var valid = true
                    if marker == 0x60 { for i in (body + count)..<end where char(i) == 0x60 { valid = false; break } }
                    if valid { fence = (marker, count, lineStart) }
                }
            }
            lineStart = next
            lineIndex += 1
        }
        if let open = fence { blocks.codeBlocks.append(NSRange(location: open.start, length: length - open.start)) }
        return blocks
    }

    /// A line of three or more `marker` characters only (and trailing spaces).
    private static func isDelimiter(_ char: (Int) -> unichar, _ start: Int, _ end: Int, _ marker: Character) -> Bool {
        let m = marker.utf16.first!
        var i = start, count = 0
        while i < end, char(i) == m { count += 1; i += 1 }
        guard count == 3 else { return false }
        while i < end { if char(i) != 0x20 && char(i) != 0x09 { return false }; i += 1 }
        return true
    }

    // MARK: Tokens

    /// The tokens of the whole lines that `range` touches. Ranges in
    /// `blocks` must be current for `text`.
    public static func tokens(in text: NSString, range: NSRange, blocks: MarkdownBlocks) -> [MarkdownToken] {
        guard text.length > 0 else { return [] }
        let lines = text.lineRange(for: NSRange(location: min(range.location, text.length),
                                                length: min(range.length, max(0, text.length - range.location))))
        var tokens: [MarkdownToken] = []
        var protected: [NSRange] = []

        // Frontmatter and code blocks: their own look, nothing inside them.
        if let front = blocks.frontmatter, let part = intersection(front, lines) {
            protected.append(front)
            tokens.append(MarkdownToken(range: part, kind: .frontmatter))
            text.enumerateSubstrings(in: part, options: [.byLines]) { line, lineRange, _, _ in
                guard let line else { return }
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == "---" || trimmed == "..." {
                    tokens.append(MarkdownToken(range: lineRange, kind: .frontmatterDelimiter))
                } else if let colon = line.firstIndex(of: ":"), !line.hasPrefix(" "), !line.hasPrefix("-") {
                    let length = line.utf16.distance(from: line.startIndex, to: colon)
                    tokens.append(MarkdownToken(range: NSRange(location: lineRange.location, length: length), kind: .frontmatterKey))
                }
            }
        }
        for block in blocks.codeBlocks {
            guard let part = intersection(block, lines) else { continue }
            protected.append(block)
            let first = text.lineRange(for: NSRange(location: block.location, length: 0))
            let lastLine = text.lineRange(for: NSRange(location: max(block.location, NSMaxRange(block) - 1), length: 0))
            let closed = lastLine.location != first.location && isFenceLine(text.substring(with: lastLine))
            tokens.append(MarkdownToken(range: part, kind: .codeBlock))
            if let fence = intersection(first, part) { tokens.append(MarkdownToken(range: fence, kind: .codeFence)) }
            if closed, let fence = intersection(lastLine, part) { tokens.append(MarkdownToken(range: fence, kind: .codeFence)) }
        }

        // Inline code spans hide everything inside them.
        for match in inlineCode.matches(in: text as String, range: lines) where !isInside(match.range, protected) {
            tokens.append(MarkdownToken(range: match.range, kind: .inlineCode))
            protected.append(match.range)
        }
        protected.sort { $0.location < $1.location }

        func add(_ regex: NSRegularExpression, _ build: (NSTextCheckingResult) -> [MarkdownToken]) {
            for match in regex.matches(in: text as String, range: lines) where !isInside(match.range, protected) {
                tokens += build(match)
            }
        }

        // Line structure.
        add(heading) { m in
            let level = m.range(at: 1).length
            return [MarkdownToken(range: m.range, kind: .heading(level)),
                    MarkdownToken(range: NSRange(location: m.range(at: 1).location, length: m.range(at: 1).length + (m.range(at: 2).length)), kind: .syntax)]
        }
        add(rule) { [MarkdownToken(range: $0.range, kind: .horizontalRule)] }
        add(quote) { m in
            [MarkdownToken(range: m.range, kind: .quote), MarkdownToken(range: m.range(at: 1), kind: .quoteMarker)]
        }
        var ruleLines = Set<Int>()
        for token in tokens where token.kind == .horizontalRule { ruleLines.insert(token.range.location) }
        add(list) { m in
            guard !ruleLines.contains(m.range.location) else { return [] }
            var result = [MarkdownToken(range: m.range(at: 2), kind: .listMarker)]
            let box = m.range(at: 3)
            if box.location != NSNotFound {
                result.append(MarkdownToken(range: box, kind: .taskMarker))
                let state = text.substring(with: NSRange(location: box.location + 1, length: 1))
                if state != " " {
                    let rest = NSRange(location: NSMaxRange(box), length: NSMaxRange(m.range) - NSMaxRange(box))
                    if rest.length > 0 { result.append(MarkdownToken(range: rest, kind: .taskDone)) }
                }
            }
            return result
        }

        // Inline.
        add(comment) { [MarkdownToken(range: $0.range, kind: .comment)] }
        add(wiki) { m in
            let isEmbed = m.range(at: 1).length > 0
            let inner = text.substring(with: m.range(at: 2))
            let open = NSRange(location: m.range.location, length: m.range(at: 2).location - m.range.location)
            let close = NSRange(location: NSMaxRange(m.range(at: 2)), length: 2)
            var result = [MarkdownToken(range: m.range, kind: isEmbed ? .embed : .wikiLink,
                                        target: isEmbed ? .embed(inner) : .wikiLink(inner)),
                          MarkdownToken(range: open, kind: .syntax), MarkdownToken(range: close, kind: .syntax)]
            // With an alias, the target part reads as syntax: the alias is what shows.
            if !isEmbed, let bar = inner.firstIndex(of: "|") {
                let length = inner.utf16.distance(from: inner.startIndex, to: bar) + 1
                result.append(MarkdownToken(range: NSRange(location: m.range(at: 2).location, length: length), kind: .syntax))
            }
            return result
        }
        add(markdownLink) { m in
            let destination = m.range(at: 3)
            let raw = text.substring(with: destination).trimmingCharacters(in: .whitespaces)
            let target: MarkdownLinkTarget? = URL(string: raw).flatMap { $0.scheme == nil ? nil : .url($0) }
                ?? (raw.isEmpty ? nil : .wikiLink(raw.removingPercentEncoding ?? raw))
            return [MarkdownToken(range: m.range, kind: .link, target: target),
                    MarkdownToken(range: m.range(at: 2), kind: .syntax),
                    MarkdownToken(range: NSRange(location: destination.location - 2, length: destination.length + 3), kind: .linkDestination)]
        }
        let linked = tokens.filter { $0.kind == .link || $0.kind == .wikiLink || $0.kind == .embed }.map(\.range)
        add(bareURL) { m in
            guard !isInside(m.range, linked), let url = URL(string: text.substring(with: m.range)) else { return [] }
            return [MarkdownToken(range: m.range, kind: .url, target: .url(url))]
        }
        add(bold) { m in Self.wrapped(m, .bold, markerLength: 2) }
        add(italic) { m in Self.wrapped(m, .italic, markerLength: 1) }
        add(strike) { m in Self.wrapped(m, .strikethrough, markerLength: 2) }
        add(highlight) { m in Self.wrapped(m, .highlight, markerLength: 2) }
        add(blockReference) { [MarkdownToken(range: $0.range(at: 1), kind: .blockReference)] }
        let urls = tokens.filter { $0.kind == .url || $0.kind == .linkDestination || $0.kind == .link }.map(\.range)
        add(InlineTags.pattern) { m in
            let name = text.substring(with: m.range(at: 1))
            guard name.contains(where: { !$0.isNumber }), !isInside(m.range, urls) else { return [] }
            // A heading's "#" is never a tag: the pattern needs a character after it.
            return [MarkdownToken(range: m.range, kind: .tag, target: .tag(name))]
        }
        return tokens
    }

    private static func wrapped(_ m: NSTextCheckingResult, _ kind: MarkdownTokenKind, markerLength: Int) -> [MarkdownToken] {
        let r = m.range
        return [MarkdownToken(range: r, kind: kind),
                MarkdownToken(range: NSRange(location: r.location, length: markerLength), kind: .syntax),
                MarkdownToken(range: NSRange(location: NSMaxRange(r) - markerLength, length: markerLength), kind: .syntax)]
    }

    static func isFenceLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    private static func intersection(_ a: NSRange, _ b: NSRange) -> NSRange? {
        let i = NSIntersectionRange(a, b)
        return i.length > 0 ? i : nil
    }

    /// Whether `range` overlaps any of `ranges`.
    private static func isInside(_ range: NSRange, _ ranges: [NSRange]) -> Bool {
        ranges.contains { NSIntersectionRange($0, range).length > 0 || ($0.location <= range.location && range.location < NSMaxRange($0)) }
    }

    // MARK: Patterns (one line at a time: none crosses a line break)

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = [.anchorsMatchLines]) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let heading = regex(#"^ {0,3}(#{1,6})([ \t]+|$)[^\n\r]*"#)
    private static let rule = regex(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private static let quote = regex(#"^ {0,3}((?:>[ \t]?)+)[^\n\r]*"#)
    private static let list = regex(#"^[ \t]*(([-*+]|\d{1,9}[.)])[ \t]+)(\[[ xX\-/>]\][ \t]?)?[^\n\r]*"#)
    private static let inlineCode = regex(#"(?<!`)(`+)(?!`)[^\n\r]+?(?<!`)\1(?!`)"#)
    private static let comment = regex(#"%%[^\n\r]*?%%"#)
    private static let wiki = regex(#"(!?)\[\[([^\[\]\n\r]+?)\]\]"#)
    private static let markdownLink = regex(#"!?\[([^\[\]\n\r]*)\](\()([^()\s]*(?:\([^()\s]*\)[^()\s]*)*)\)"#)
    private static let bareURL = regex(#"\bhttps?://[^\s<>\[\]()]+[^\s<>\[\]().,;:!?'"]"#)
    private static let bold = regex(#"(?<![*\\])\*\*(?=\S)[^\n\r]*?(?<=\S)\*\*(?!\*)|(?<![_\w\\])__(?=\S)[^\n\r]*?(?<=\S)__(?![_\w])"#)
    private static let italic = regex(#"(?<![*\\])\*(?=[^\s*])[^*\n\r]*?(?<=[^\s*\\])\*(?!\*)|(?<![_\w\\])_(?=[^\s_])[^_\n\r]*?(?<=[^\s_])_(?![_\w])"#)
    private static let strike = regex(#"~~(?=\S)[^\n\r]*?(?<=\S)~~"#)
    private static let highlight = regex(#"==(?=\S)[^\n\r]*?(?<=\S)=="#)
    private static let blockReference = regex(#"[ \t](\^[A-Za-z0-9\-]+)[ \t]*$"#)
}
