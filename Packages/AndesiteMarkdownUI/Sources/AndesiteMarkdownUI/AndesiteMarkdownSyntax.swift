import Foundation

/// Lossless compatibility between Andesite's Obsidian-style wiki links and
/// Segno's markdown engine.
///
/// Andesite stores [[target#fragment|alias]], where the suffix is the visible
/// label. Segno uses [[visible label|opaque target ID]], so its native editor
/// would otherwise hide an Andesite alias and treat it as an identifier.
///
/// Swapping the two fields is an involution (applying it twice restores the
/// original bytes), so the external Binding always contains Andesite Markdown.
/// Links in fenced code, inline code and indented code are not transformed.
public enum AndesiteMarkdownSyntax {
    public static func forEngine(_ markdown: String) -> String {
        swapWikiLinkFields(markdown)
    }

    public static func fromEngine(_ markdown: String) -> String {
        swapWikiLinkFields(markdown)
    }

    /// One pass over the text's UTF-16 code units. A swap keeps the link's
    /// length (`[[a|b]]` → `[[b|a]]`), so it is done in place in a copy of
    /// the buffer; text without any aliased link is returned as it is. This
    /// runs on every keystroke, so it never allocates per line or character.
    private static func swapWikiLinkFields(_ text: String) -> String {
        guard text.contains("[["), text.contains("|") else { return text }
        let source = Array(text.utf16)
        var output: [UInt16]?
        let length = source.count
        var lineStart = 0
        var fence: (character: UInt16, count: Int)?

        while lineStart < length {
            // The line and its terminator, as NSString.lineRange draws them.
            var contentEnd = lineStart
            while contentEnd < length, !isLineBreak(source[contentEnd]) { contentEnd += 1 }
            var lineEnd = contentEnd
            if lineEnd < length {
                lineEnd += source[lineEnd] == 0x0D && lineEnd + 1 < length && source[lineEnd + 1] == 0x0A ? 2 : 1
            }
            // Only CR and LF are trimmed from the content (U+2028 and the
            // like stay in it, as before).
            if contentEnd < lineEnd, source[contentEnd] != 0x0A, source[contentEnd] != 0x0D {
                contentEnd = lineEnd
            }

            var indent = 0
            while lineStart + indent < contentEnd, source[lineStart + indent] == 0x20 { indent += 1 }
            let bodyStart = lineStart + indent
            var marker: UInt16 = 0
            var markerCount = 0
            if indent <= 3 && bodyStart < contentEnd {
                let c = source[bodyStart]
                if c == 0x60 || c == 0x7E {
                    marker = c
                    while bodyStart + markerCount < contentEnd, source[bodyStart + markerCount] == c { markerCount += 1 }
                }
            }

            if let active = fence {
                if marker == active.character && markerCount >= active.count {
                    var trailingWhitespaceOnly = true
                    for index in (bodyStart + markerCount)..<contentEnd where source[index] != 0x20 && source[index] != 0x09 {
                        trailingWhitespaceOnly = false
                        break
                    }
                    if trailingWhitespaceOnly { fence = nil }
                }
            } else if markerCount >= 3 {
                fence = (marker, markerCount)
            } else if indent < 4 {
                rewriteLine(source, start: lineStart, end: contentEnd, into: &output)
            }
            lineStart = lineEnd
        }
        guard let output else { return text }
        return output.withUnsafeBufferPointer { buffer in
            NSString(characters: buffer.baseAddress!, length: buffer.count) as String
        }
    }

    private static func isLineBreak(_ c: UInt16) -> Bool {
        c == 0x0A || c == 0x0D || c == 0x85 || c == 0x2028 || c == 0x2029
    }

    /// Swaps the fields of each `[[a|b]]` on one line (not embeds, inline
    /// code or escaped brackets), writing into `output`, made on first use.
    private static func rewriteLine(_ source: [UInt16], start: Int, end: Int, into output: inout [UInt16]?) {
        var index = start
        var inlineCodeRun: Int?

        while index < end {
            let c = source[index]
            if c == 0x5C { // Backslash-escaped markdown syntax.
                index += min(2, end - index)
                continue
            }
            if c == 0x60 { // Inline backtick spans may contain wiki examples.
                var count = 1
                while index + count < end, source[index + count] == 0x60 { count += 1 }
                if inlineCodeRun == nil {
                    inlineCodeRun = count
                } else if inlineCodeRun == count {
                    inlineCodeRun = nil
                }
                index += count
                continue
            }

            if inlineCodeRun == nil && c == 0x5B && index + 1 < end, source[index + 1] == 0x5B {
                let isEmbed = index > start && source[index - 1] == 0x21
                var cursor = index + 2
                var pipe = -1, pipes = 0
                while cursor + 1 < end {
                    let ch = source[cursor]
                    if ch == 0x5B || ch == 0x5D { break }
                    if ch == 0x7C { pipe = cursor; pipes += 1 }
                    cursor += 1
                }
                if cursor + 1 < end && source[cursor] == 0x5D && source[cursor + 1] == 0x5D {
                    // Exactly two non-empty fields: the target and the alias.
                    if !isEmbed && pipes == 1 && pipe > index + 2 && pipe < cursor - 1 {
                        if output == nil { output = source }
                        let first = source[(index + 2)..<pipe], second = source[(pipe + 1)..<cursor]
                        var write = index + 2
                        for unit in second { output![write] = unit; write += 1 }
                        output![write] = 0x7C; write += 1
                        for unit in first { output![write] = unit; write += 1 }
                    }
                    index = cursor + 2
                    continue
                }
            }
            index += 1
        }
    }
}
