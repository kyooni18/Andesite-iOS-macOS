import Foundation

/// A GFM table as a grid: its header, the column alignments and the body
/// rows. The table editor works on this model and writes it back as source,
/// so cells are edited without touching the Markdown around them.
struct MarkdownTable: Equatable {
    enum Alignment: Equatable, CaseIterable {
        case none, left, center, right
    }

    var header: [String]
    var alignments: [Alignment]
    var rows: [[String]]

    var columnCount: Int { header.count }

    /// A table found in the text: its range (from the header's first
    /// character to the last row's last character) and its contents.
    struct Located {
        var range: NSRange
        var source: String
        var table: MarkdownTable
    }

    /// The table the caret is in, or nil when the caret is not in one (or
    /// the table sits inside a fenced code block).
    static func locate(at location: Int, in text: String) -> Located? {
        let ns = text as NSString
        guard location <= ns.length else { return nil }
        var ranges: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            ranges.append(range)
        }
        let lines = ranges.map { ns.substring(with: $0) }
        guard let caret = ranges.firstIndex(where: { location >= $0.location && location <= NSMaxRange($0) }),
              hasPipe(lines[caret]) else { return nil }

        // The block of consecutive pipe rows around the caret.
        var top = caret, bottom = caret
        while top > 0, hasPipe(lines[top - 1]) { top -= 1 }
        while bottom + 1 < lines.count, hasPipe(lines[bottom + 1]) { bottom += 1 }

        // The table's separator row: the nearest one at or above the caret's
        // row, with the header directly above it.
        guard top + 1 <= bottom,
              let separator = (top + 1...bottom).last(where: { $0 - 1 <= caret && isSeparator(lines[$0]) }) else { return nil }
        let header = separator - 1

        var fenced = false
        for line in lines[..<header] where isFence(line) { fenced.toggle() }
        guard !fenced, let table = MarkdownTable(lines: Array(lines[header...bottom])) else { return nil }

        let start = ranges[header].location
        let range = NSRange(location: start, length: NSMaxRange(ranges[bottom]) - start)
        return Located(range: range, source: ns.substring(with: range), table: table)
    }

    /// Parses the table's lines: header, separator, then body rows. Nil when
    /// the separator's columns do not match the header's.
    init?(lines: [String]) {
        guard lines.count >= 2 else { return nil }
        let header = Self.cells(lines[0])
        let separator = Self.cells(lines[1])
        guard separator.count == header.count, Self.isSeparator(lines[1]) else { return nil }
        self.header = header
        self.alignments = separator.map { cell in
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): .center
            case (true, false): .left
            case (false, true): .right
            case (false, false): .none
            }
        }
        self.rows = lines.dropFirst(2).map { Self.padded(Self.cells($0), to: header.count) }
    }

    init(header: [String], alignments: [Alignment], rows: [[String]]) {
        self.header = header
        self.alignments = alignments
        self.rows = rows.map { Self.padded($0, to: header.count) }
    }

    /// The table as Markdown source, one line per row, without a trailing line break.
    func markdown() -> String {
        func line(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        }
        let divider = alignments.map { alignment -> String in
            switch alignment {
            case .none: "---"
            case .left: ":--"
            case .center: ":-:"
            case .right: "--:"
            }
        }
        return ([line(header), line(divider)] + rows.map(line)).joined(separator: "\n")
    }

    // MARK: Editing

    mutating func insertRow(at index: Int) {
        rows.insert(Array(repeating: "", count: columnCount), at: min(max(index, 0), rows.count))
    }

    mutating func removeRow(at index: Int) {
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    mutating func insertColumn(at index: Int) {
        let index = min(max(index, 0), columnCount)
        header.insert("", at: index)
        alignments.insert(.none, at: index)
        for row in rows.indices { rows[row].insert("", at: index) }
    }

    /// Keeps at least one column.
    mutating func removeColumn(at index: Int) {
        guard columnCount > 1, header.indices.contains(index) else { return }
        header.remove(at: index)
        alignments.remove(at: index)
        for row in rows.indices { rows[row].remove(at: index) }
    }

    // MARK: Parsing helpers

    /// The cells of a row: the text between its pipes, with `\|` read as a
    /// literal pipe. Leading and trailing pipes are optional.
    static func cells(_ line: String) -> [String] {
        var body = Substring(line.trimmingCharacters(in: .whitespaces))
        if body.hasPrefix("|") { body = body.dropFirst() }
        if body.hasSuffix("|"), !body.hasSuffix("\\|") { body = body.dropLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in body {
            if escaped {
                if character != "|" { current.append("\\") }
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func hasPipe(_ line: String) -> Bool {
        line.contains("|") && !line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isSeparator(_ line: String) -> Bool {
        guard hasPipe(line) else { return false }
        return cells(line).allSatisfy { cell in
            cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    private static func isFence(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    private static func padded(_ cells: [String], to count: Int) -> [String] {
        cells.count >= count ? Array(cells.prefix(count)) : cells + Array(repeating: "", count: count - cells.count)
    }
}
