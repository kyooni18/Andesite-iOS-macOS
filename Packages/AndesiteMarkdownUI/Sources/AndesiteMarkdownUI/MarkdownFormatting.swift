import Foundation

/// A change to the text: replace `range` with `replacement`, then select
/// `selection` (in the text after the change). Ranges are UTF-16.
public struct MarkdownEdit: Equatable, Sendable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange

    public init(range: NSRange, replacement: String, selection: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }

    /// `text` with the edit applied.
    public func applied(to text: String) -> String {
        (text as NSString).replacingCharacters(in: range, with: replacement)
    }
}

/// Formatting commands from the editing toolbar and keyboard shortcuts,
/// as edits to the Markdown source. They follow the selection: wrapping
/// what is selected, toggling off what is already formatted, and acting on
/// every line the selection touches for line formats.
public enum MarkdownFormat: String, CaseIterable, Sendable {
    case bold, italic, underline, strikethrough, highlight, code
    case link, wikiLink, tag
    case heading, bulletList, numberedList, checklist, quote, table
    case indent, outdent
}

public enum MarkdownFormatting {
    public static func edit(_ format: MarkdownFormat, in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        let selection = clamp(selection, ns.length)
        switch format {
        case .bold: return wrap(ns, selection, "**")
        case .italic: return wrap(ns, selection, "*")
        case .underline: return wrapPair(ns, selection, open: "<u>", close: "</u>")
        case .strikethrough: return wrap(ns, selection, "~~")
        case .highlight: return wrap(ns, selection, "==")
        case .code: return wrap(ns, selection, "`")
        case .link: return link(ns, selection)
        case .wikiLink:
            let selected = ns.substring(with: selection)
            return MarkdownEdit(range: selection, replacement: "[[\(selected)]]",
                                selection: NSRange(location: selection.location + 2 + (selected as NSString).length, length: 0))
        case .tag:
            let selected = ns.substring(with: selection).replacingOccurrences(of: " ", with: "-")
            let needsSpace = selection.location > 0 && !isSpace(ns.character(at: selection.location - 1))
            let insert = (needsSpace ? " #" : "#") + selected
            return MarkdownEdit(range: selection, replacement: insert,
                                selection: NSRange(location: selection.location + (insert as NSString).length, length: 0))
        case .heading: return lines(ns, selection) { line in
            let (indent, rest) = splitIndent(line)
            let hashes = rest.prefix { $0 == "#" }.count
            let isHeading = hashes > 0 && hashes <= 6 && (rest.count == hashes || rest.dropFirst(hashes).first == " ")
            let level = isHeading ? hashes : 0
            let body = isHeading ? String(rest.dropFirst(hashes).dropFirst(rest.count > hashes ? 1 : 0)) : rest
            // # → ## → ### → plain text.
            let next = level >= 3 ? 0 : level + 1
            return indent + (next == 0 ? "" : String(repeating: "#", count: next) + " ") + body
        }
        case .bulletList: return toggleLinePrefix(ns, selection, matches: { bulletPrefix($0) != nil },
                                                  remove: { removing(bulletPrefix($0), from: $0) },
                                                  add: { line, _ in "- " + strippingListMarker(line) })
        case .numberedList: return toggleLinePrefix(ns, selection, matches: { numberPrefix($0) != nil },
                                                    remove: { removing(numberPrefix($0), from: $0) },
                                                    add: { line, n in "\(n). " + strippingListMarker(line) })
        case .checklist: return lines(ns, selection) { line in
            let (indent, rest) = splitIndent(line)
            if let box = taskPrefix(rest) {
                let checked = box.contains("[x]") || box.contains("[X]")
                // Unchecked → checked → plain text.
                return indent + (checked ? String(rest.dropFirst(box.count)) : box.replacingOccurrences(of: "[ ]", with: "[x]") + rest.dropFirst(box.count))
            }
            return indent + "- [ ] " + strippingListMarker(rest)
        }
        case .quote: return toggleLinePrefix(ns, selection, matches: { $0.hasPrefix(">") },
                                             remove: { String($0.dropFirst($0.hasPrefix("> ") ? 2 : 1)) },
                                             add: { line, _ in "> " + line })
        case .table: return table(ns, selection)
        case .indent: return lines(ns, selection, indentOnly: true) { "\t" + $0 }
        case .outdent: return lines(ns, selection, indentOnly: true) { line in
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            let spaces = line.prefix { $0 == " " }.count
            return String(line.dropFirst(min(spaces, 4)))
        }
        }
    }

    /// What pressing Return at `location` does in a list: continues it
    /// with the next marker, or, on an empty item, ends it. Nil means an
    /// ordinary line break.
    public static func continuation(in text: String, at location: Int) -> MarkdownEdit? {
        let ns = text as NSString
        guard location <= ns.length else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        var lineEnd = NSMaxRange(lineRange)
        while lineEnd > lineRange.location, [0x0A, 0x0D].contains(ns.character(at: lineEnd - 1)) { lineEnd -= 1 }
        // Only at the end of the line's text, so Return mid-line just splits it.
        guard location == lineEnd || ns.substring(with: NSRange(location: location, length: lineEnd - location)).allSatisfy(\.isWhitespace) else { return nil }
        let line = ns.substring(with: NSRange(location: lineRange.location, length: lineEnd - lineRange.location))
        let (indent, rest) = splitIndent(line)
        let marker: String
        let next: String
        if let box = taskPrefix(rest) {
            marker = box
            next = String(box.prefix { $0 != "[" }) + "[ ] "
        } else if let bullet = bulletPrefix(rest) {
            marker = bullet
            next = bullet
        } else if let number = numberPrefix(rest) {
            marker = number
            let digits = number.prefix { $0.isNumber }
            next = "\((Int(digits) ?? 0) + 1)" + number.dropFirst(digits.count)
        } else if rest.hasPrefix("> ") {
            marker = "> "
            next = "> "
        } else {
            return nil
        }
        let content = rest.dropFirst(marker.count)
        if content.trimmingCharacters(in: .whitespaces).isEmpty {
            // An empty item: Return ends the list, leaving a blank line.
            let range = NSRange(location: lineRange.location, length: lineEnd - lineRange.location)
            return MarkdownEdit(range: range, replacement: "", selection: NSRange(location: lineRange.location, length: 0))
        }
        let insert = "\n" + indent + next
        return MarkdownEdit(range: NSRange(location: location, length: 0), replacement: insert,
                            selection: NSRange(location: location + (insert as NSString).length, length: 0))
    }

    /// A starter table on its own paragraph: `columns` columns and `rows`
    /// empty body rows. The first header cell is selected so typing
    /// replaces it.
    private static func table(_ ns: NSString, _ selection: NSRange, columns: Int = 2, rows: Int = 1) -> MarkdownEdit {
        let columns = max(1, columns), rows = max(1, rows)
        let lineStart = ns.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        let lead = before.trimmingCharacters(in: .whitespaces).isEmpty ? "" : "\n\n"
        let header = "| " + (1...columns).map { "Column \($0)" }.joined(separator: " | ") + " |"
        let divider = "|" + String(repeating: " --- |", count: columns)
        let body = "|" + String(repeating: "  |", count: columns)
        let block = lead + ([header, divider] + Array(repeating: body, count: rows)).joined(separator: "\n") + "\n"
        let cell = ("| " as NSString).length
        return MarkdownEdit(range: selection, replacement: block,
                            selection: NSRange(location: selection.location + (lead as NSString).length + cell,
                                               length: ("Column 1" as NSString).length))
    }

    /// A table with `columns` columns and `rows` body rows.
    public static func table(columns: Int, rows: Int, in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        return table(ns, clamp(selection, ns.length), columns: columns, rows: rows)
    }

    /// Sets the selected lines to heading `level` (1...6), or back to plain
    /// text when they already are at that level.
    public static func heading(level: Int, in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        let level = min(max(level, 1), 6)
        return lines(ns, clamp(selection, ns.length)) { line in
            let (indent, rest) = splitIndent(line)
            let hashes = rest.prefix { $0 == "#" }.count
            let isHeading = hashes > 0 && hashes <= 6 && (rest.count == hashes || rest.dropFirst(hashes).first == " ")
            let body = isHeading ? String(rest.dropFirst(hashes).dropFirst(rest.count > hashes ? 1 : 0)) : rest
            if isHeading && hashes == level { return indent + body }
            return indent + String(repeating: "#", count: level) + " " + body
        }
    }

    /// `![[selection]]`: embeds a note or file.
    public static func embed(in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        let selection = clamp(selection, ns.length)
        let selected = ns.substring(with: selection)
        return MarkdownEdit(range: selection, replacement: "![[\(selected)]]",
                            selection: NSRange(location: selection.location + 3 + (selected as NSString).length, length: 0))
    }

    /// `![selection](url)`: an image from a web address; "url" is selected.
    public static func image(in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        let selection = clamp(selection, ns.length)
        let selected = ns.substring(with: selection)
        let urlStart = selection.location + 2 + (selected as NSString).length + 2
        return MarkdownEdit(range: selection, replacement: "![\(selected)](url)",
                            selection: NSRange(location: urlStart, length: 3))
    }

    /// A fenced code block on its own lines around the selection; the caret
    /// goes after the opening fence when nothing is selected.
    public static func codeBlock(in text: String, selection: NSRange) -> MarkdownEdit {
        let ns = text as NSString
        let selection = clamp(selection, ns.length)
        let lineStart = ns.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        let lead = before.isEmpty ? "" : "\n"
        let selected = ns.substring(with: selection)
        let open = lead + "```\n"
        return MarkdownEdit(range: selection, replacement: open + selected + "\n```\n",
                            selection: NSRange(location: selection.location + (open as NSString).length,
                                               length: (selected as NSString).length))
    }

    // MARK: Inline

    /// Wraps with a distinct opener and closer (`<u>…</u>`), toggling off
    /// when the selection is already wrapped the same way.
    private static func wrapPair(_ ns: NSString, _ selection: NSRange, open: String, close: String) -> MarkdownEdit {
        let o = (open as NSString).length
        let c = (close as NSString).length
        let selected = ns.substring(with: selection)
        if selection.location >= o, NSMaxRange(selection) + c <= ns.length,
           ns.substring(with: NSRange(location: selection.location - o, length: o)) == open,
           ns.substring(with: NSRange(location: NSMaxRange(selection), length: c)) == close {
            return MarkdownEdit(range: NSRange(location: selection.location - o, length: selection.length + o + c),
                                replacement: selected, selection: NSRange(location: selection.location - o, length: selection.length))
        }
        if selection.length >= o + c, selected.hasPrefix(open), selected.hasSuffix(close) {
            let inner = ns.substring(with: NSRange(location: selection.location + o, length: selection.length - o - c))
            return MarkdownEdit(range: selection, replacement: inner,
                                selection: NSRange(location: selection.location, length: (inner as NSString).length))
        }
        if selection.length == 0 {
            return MarkdownEdit(range: selection, replacement: open + close, selection: NSRange(location: selection.location + o, length: 0))
        }
        return MarkdownEdit(range: selection, replacement: open + selected + close,
                            selection: NSRange(location: selection.location + o, length: selection.length))
    }

    private static func wrap(_ ns: NSString, _ selection: NSRange, _ marker: String) -> MarkdownEdit {
        let m = (marker as NSString).length
        let selected = ns.substring(with: selection)
        // Already wrapped around the selection: unwrap.
        if selection.location >= m, NSMaxRange(selection) + m <= ns.length,
           ns.substring(with: NSRange(location: selection.location - m, length: m)) == marker,
           ns.substring(with: NSRange(location: NSMaxRange(selection), length: m)) == marker,
           !(marker == "*" && selection.location >= 2 && ns.substring(with: NSRange(location: selection.location - 2, length: 2)) == "**"
             && !(selection.location >= 3 && ns.substring(with: NSRange(location: selection.location - 3, length: 3)) == "***")) {
            return MarkdownEdit(range: NSRange(location: selection.location - m, length: selection.length + 2 * m),
                                replacement: selected, selection: NSRange(location: selection.location - m, length: selection.length))
        }
        // The selection includes its markers: unwrap.
        if selection.length >= 2 * m, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = ns.substring(with: NSRange(location: selection.location + m, length: selection.length - 2 * m))
            return MarkdownEdit(range: selection, replacement: inner,
                                selection: NSRange(location: selection.location, length: (inner as NSString).length))
        }
        // Keep spaces at the selection's ends outside the markers ("**a** " not "**a **").
        let leading = selected.prefix { $0 == " " }.utf16.count
        let trailing = selected.reversed().prefix { $0 == " " }.map(String.init).joined().utf16.count
        if leading + trailing < selection.length {
            let core = NSRange(location: selection.location + leading, length: selection.length - leading - trailing)
            let inner = ns.substring(with: core)
            return MarkdownEdit(range: core, replacement: marker + inner + marker,
                                selection: NSRange(location: core.location + m, length: core.length))
        }
        return MarkdownEdit(range: selection, replacement: marker + selected + marker,
                            selection: NSRange(location: selection.location + m, length: selection.length))
    }

    private static func link(_ ns: NSString, _ selection: NSRange) -> MarkdownEdit {
        let selected = ns.substring(with: selection)
        if let url = URL(string: selected), url.scheme != nil, !selected.contains(" ") {
            // A URL selected: it becomes the destination; type the text.
            return MarkdownEdit(range: selection, replacement: "[](\(selected))", selection: NSRange(location: selection.location + 1, length: 0))
        }
        let replacement = "[\(selected)](url)"
        let urlStart = selection.location + 1 + (selected as NSString).length + 2
        return MarkdownEdit(range: selection, replacement: replacement,
                            selection: selected.isEmpty ? NSRange(location: selection.location + 1, length: 0)
                                                        : NSRange(location: urlStart, length: 3))
    }

    // MARK: Lines

    /// Applies `transform` to every line the selection touches.
    private static func lines(_ ns: NSString, _ selection: NSRange, indentOnly: Bool = false,
                              _ transform: (String) -> String) -> MarkdownEdit {
        let (range, lines) = selectedLines(ns, selection)
        let changed = lines.map(transform)
        return lineEdit(ns, selection, range, lines, changed)
    }

    private static func toggleLinePrefix(_ ns: NSString, _ selection: NSRange, matches: (String) -> Bool,
                                         remove: (String) -> String, add: (String, Int) -> String) -> MarkdownEdit {
        let (range, lines) = selectedLines(ns, selection)
        let content = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty || lines.count == 1 }
        let allHave = !content.isEmpty && content.allSatisfy { matches(splitIndent($0).1) }
        var number = 0
        let changed = lines.map { line -> String in
            let (indent, rest) = splitIndent(line)
            if lines.count > 1 && line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allHave { return indent + remove(rest) }
            number += 1
            return indent + add(rest, number)
        }
        return lineEdit(ns, selection, range, lines, changed)
    }

    private static func lineEdit(_ ns: NSString, _ selection: NSRange, _ range: NSRange,
                                 _ lines: [String], _ changed: [String]) -> MarkdownEdit {
        let replacement = changed.joined(separator: "\n")
        if lines.count == 1 {
            // Keep the caret where it was in the line's text.
            let delta = (changed[0] as NSString).length - (lines[0] as NSString).length
            let offset = selection.location - range.location
            let (oldIndent, oldRest) = splitIndent(lines[0])
            let prefixEnd = (oldIndent as NSString).length + (oldRest as NSString).length - (strippingAllMarkers(oldRest) as NSString).length
            let moved = offset >= prefixEnd ? offset + delta : min(offset, (changed[0] as NSString).length)
            let location = range.location + max(0, min(moved, (changed[0] as NSString).length))
            return MarkdownEdit(range: range, replacement: replacement,
                                selection: NSRange(location: location, length: min(selection.length, max(0, NSMaxRange(range) + delta - location))))
        }
        return MarkdownEdit(range: range, replacement: replacement,
                            selection: NSRange(location: range.location, length: (replacement as NSString).length))
    }

    /// The selected lines' range (without the last line break) and text.
    private static func selectedLines(_ ns: NSString, _ selection: NSRange) -> (NSRange, [String]) {
        var range = ns.lineRange(for: selection)
        // A selection ending at a line's start doesn't include that line.
        if selection.length > 0, NSMaxRange(selection) == range.location + range.length,
           NSMaxRange(selection) > 0, ns.character(at: NSMaxRange(selection) - 1) == 0x0A {
            range = ns.lineRange(for: NSRange(location: selection.location, length: selection.length - 1))
        }
        var end = NSMaxRange(range)
        while end > range.location, [0x0A, 0x0D].contains(ns.character(at: end - 1)) { end -= 1 }
        range.length = end - range.location
        let text = ns.substring(with: range)
        return (range, text.components(separatedBy: "\n"))
    }

    // MARK: Line markers

    static func splitIndent(_ line: String) -> (String, String) {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        return (String(indent), String(line.dropFirst(indent.count)))
    }

    /// "- ", "* " or "+ " (not a task).
    static func bulletPrefix(_ rest: String) -> String? {
        guard let first = rest.first, "-*+".contains(first), rest.dropFirst().first == " ", taskPrefix(rest) == nil else { return nil }
        return String(first) + " "
    }

    /// "1. " or "1) ".
    static func numberPrefix(_ rest: String) -> String? {
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count < 10 else { return nil }
        let after = rest.dropFirst(digits.count)
        guard let mark = after.first, mark == "." || mark == ")", after.dropFirst().first == " " else { return nil }
        return String(digits) + String(mark) + " "
    }

    /// "- [ ] ", "* [x] ", "1. [ ] ".
    static func taskPrefix(_ rest: String) -> String? {
        let list: String
        if let first = rest.first, "-*+".contains(first), rest.dropFirst().first == " " { list = String(first) + " " }
        else if let number = numberPrefix(rest) { list = number }
        else { return nil }
        let after = rest.dropFirst(list.count)
        guard after.count >= 3, after.first == "[", after.dropFirst(2).first == "]" else { return nil }
        let box = String(after.prefix(3))
        let space = after.dropFirst(3).first == " " ? " " : ""
        return list + box + space
    }

    static func strippingListMarker(_ rest: String) -> String {
        if let task = taskPrefix(rest) { return String(rest.dropFirst(task.count)) }
        if let bullet = bulletPrefix(rest) { return String(rest.dropFirst(bullet.count)) }
        if let number = numberPrefix(rest) { return String(rest.dropFirst(number.count)) }
        return rest
    }

    private static func strippingAllMarkers(_ rest: String) -> String {
        var text = strippingListMarker(rest)
        if text.hasPrefix("> ") { text = String(text.dropFirst(2)) }
        let hashes = text.prefix { $0 == "#" }.count
        if hashes > 0, text.dropFirst(hashes).first == " " { text = String(text.dropFirst(hashes + 1)) }
        return text
    }

    private static func removing(_ prefix: String?, from rest: String) -> String {
        guard let prefix else { return rest }
        return String(rest.dropFirst(prefix.count))
    }

    private static func isSpace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }

    private static func clamp(_ range: NSRange, _ length: Int) -> NSRange {
        let location = min(max(0, range.location), length)
        return NSRange(location: location, length: min(max(0, range.length), length - location))
    }
}

extension MarkdownFormat {
    /// The command's name in menus.
    public var title: String {
        switch self {
        case .bold: String(localized: "Bold", bundle: .module)
        case .italic: String(localized: "Italic", bundle: .module)
        case .underline: String(localized: "Underline", bundle: .module)
        case .strikethrough: String(localized: "Strikethrough", bundle: .module)
        case .highlight: String(localized: "Highlight", bundle: .module)
        case .code: String(localized: "Code", bundle: .module)
        case .link: String(localized: "Link", bundle: .module)
        case .wikiLink: String(localized: "Wiki Link", bundle: .module)
        case .tag: String(localized: "Tag", bundle: .module)
        case .heading: String(localized: "Heading", bundle: .module)
        case .bulletList: String(localized: "Bulleted List", bundle: .module)
        case .numberedList: String(localized: "Numbered List", bundle: .module)
        case .checklist: String(localized: "Checklist", bundle: .module)
        case .quote: String(localized: "Quote", bundle: .module)
        case .table: String(localized: "Table", bundle: .module)
        case .indent: String(localized: "Indent", bundle: .module)
        case .outdent: String(localized: "Outdent", bundle: .module)
        }
    }

    public var systemImage: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .strikethrough: "strikethrough"
        case .highlight: "highlighter"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .wikiLink: "link.badge.plus"
        case .tag: "number"
        case .heading: "textformat.size"
        case .bulletList: "list.bullet"
        case .numberedList: "list.number"
        case .checklist: "checklist"
        case .quote: "text.quote"
        case .table: "tablecells"
        case .indent: "increase.indent"
        case .outdent: "decrease.indent"
        }
    }

    /// The Format menu's groups, as in Notes: text styles, paragraph
    /// styles, links, then indentation.
    public static let menuGroups: [[MarkdownFormat]] = [
        [.bold, .italic, .underline, .strikethrough, .highlight, .code],
        [.heading, .bulletList, .numberedList, .checklist, .quote, .table],
        [.link, .wikiLink, .tag],
        [.indent, .outdent],
    ]

    public static var menuTitle: String { String(localized: "Format", bundle: .module) }
}
