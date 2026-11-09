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

    private static func swapWikiLinkFields(_ text: String) -> String {
        guard text.contains("[["), text.contains("|") else { return text }

        let source = text as NSString
        var result = String()
        result.reserveCapacity(text.utf16.count)
        var lineStart = 0
        var fence: (character: UInt16, count: Int)?

        while lineStart < source.length {
            let range = source.lineRange(for: NSRange(location: lineStart, length: 0))
            let lineEnd = NSMaxRange(range)
            var contentEnd = lineEnd
            while contentEnd > lineStart {
                let c = source.character(at: contentEnd - 1)
                if c != 0x0A && c != 0x0D { break }
                contentEnd -= 1
            }

            var indent = 0
            while lineStart + indent < contentEnd,
                  source.character(at: lineStart + indent) == 0x20 {
                indent += 1
            }
            let bodyStart = lineStart + indent
            var marker: UInt16 = 0
            var markerCount = 0
            if indent <= 3 && bodyStart < contentEnd {
                let c = source.character(at: bodyStart)
                if c == 0x60 || c == 0x7E {
                    marker = c
                    while bodyStart + markerCount < contentEnd,
                          source.character(at: bodyStart + markerCount) == c {
                        markerCount += 1
                    }
                }
            }

            if let active = fence {
                if marker == active.character && markerCount >= active.count {
                    var trailingWhitespaceOnly = true
                    for index in (bodyStart + markerCount)..<contentEnd {
                        let ch = source.character(at: index)
                        if ch != 0x20 && ch != 0x09 {
                            trailingWhitespaceOnly = false
                            break
                        }
                    }
                    if trailingWhitespaceOnly { fence = nil }
                }
                result.append(source.substring(with: range))
            } else if markerCount >= 3 {
                fence = (marker, markerCount)
                result.append(source.substring(with: range))
            } else if indent >= 4 {
                result.append(source.substring(with: range))
            } else {
                result.append(rewriteLine(source, start: lineStart, end: contentEnd))
                result.append(source.substring(with: NSRange(
                    location: contentEnd, length: lineEnd - contentEnd
                )))
            }

            lineStart = lineEnd
        }
        return result
    }

    private static func rewriteLine(_ source: NSString, start: Int, end: Int) -> String {
        var output = ""
        var index = start
        var inlineCodeRun: Int?

        while index < end {
            let c = source.character(at: index)
            if c == 0x5C { // Backslash-escaped markdown syntax.
                let n = min(2, end - index)
                output.append(source.substring(with: NSRange(location: index, length: n)))
                index += n
                continue
            }
            if c == 0x60 { // Inline backtick spans may contain wiki examples.
                var count = 1
                while index + count < end,
                      source.character(at: index + count) == 0x60 { count += 1 }
                if inlineCodeRun == nil {
                    inlineCodeRun = count
                } else if inlineCodeRun == count {
                    inlineCodeRun = nil
                }
                output.append(source.substring(with: NSRange(location: index, length: count)))
                index += count
                continue
            }

            if inlineCodeRun == nil && c == 0x5B && index + 1 < end,
               source.character(at: index + 1) == 0x5B {
                let isEmbed = index > start && source.character(at: index - 1) == 0x21
                var cursor = index + 2
                while cursor + 1 < end {
                    let ch = source.character(at: cursor)
                    if ch == 0x5B || (ch == 0x5D && source.character(at: cursor + 1) != 0x5D) {
                        break
                    }
                    if ch == 0x5D { break }
                    cursor += 1
                }
                if cursor + 1 < end &&
                   source.character(at: cursor) == 0x5D &&
                   source.character(at: cursor + 1) == 0x5D {
                    let innerRange = NSRange(location: index + 2, length: cursor - index - 2)
                    let inner = source.substring(with: innerRange)
                    let parts = inner.split(separator: "|", omittingEmptySubsequences: false)
                    if !isEmbed && parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty {
                        output += "[[\(parts[1])|\(parts[0])]]"
                    } else {
                        output.append(source.substring(with: NSRange(
                            location: index, length: cursor + 2 - index
                        )))
                    }
                    index = cursor + 2
                    continue
                }
            }

            output.append(source.substring(with: NSRange(location: index, length: 1)))
            index += 1
        }
        return output
    }
}
