import Foundation

/// Literal, case-insensitive matching in the native editor's UTF-16 coordinates.
enum MarkdownFind {
    static func matches(in text: String, query: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let text = text as NSString
        var matches: [NSRange] = []
        var start = 0
        while start < text.length {
            let match = text.range(of: query, options: .caseInsensitive,
                                   range: NSRange(location: start, length: text.length - start))
            guard match.location != NSNotFound, match.length > 0 else { break }
            matches.append(match)
            start = NSMaxRange(match)
        }
        return matches
    }

    static func index(in matches: [NSRange], selection: NSRange, step: Int) -> Int? {
        guard !matches.isEmpty else { return nil }
        if let current = matches.firstIndex(of: selection) {
            return (current + step % matches.count + matches.count) % matches.count
        }
        if step < 0 {
            return matches.lastIndex(where: { $0.location < selection.location }) ?? matches.count - 1
        }
        let start = step > 0 ? NSMaxRange(selection) : selection.location
        return matches.firstIndex(where: { $0.location >= start }) ?? 0
    }
}
