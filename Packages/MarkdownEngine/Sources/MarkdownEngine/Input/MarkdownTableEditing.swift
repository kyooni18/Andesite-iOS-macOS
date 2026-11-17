#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation

/// Keyboard editing inside GFM table source: Tab walks the cells (adding a
/// row after the last one) and Return starts the next row.
enum MarkdownTableEditing {
    enum Key { case tab, backtab, newline }

    struct Edit: Equatable {
        var range: NSRange
        var replacement: String
        var selection: NSRange
    }

    /// The edit for `key` with the caret at `location`, or nil when the caret
    /// is not on a table row (the key then behaves as usual).
    static func edit(_ key: Key, in text: String, at location: Int) -> Edit? {
        let ns = text as NSString
        guard location <= ns.length else { return nil }
        let lineRange = contentRange(ns.lineRange(for: NSRange(location: location, length: 0)), ns)
        guard let pipes = pipePositions(ns, lineRange), pipes.count >= 2 else { return nil }
        let columns = pipes.count - 1
        let next = nextLine(after: lineRange, ns)

        switch key {
        case .tab:
            if isSeparator(ns, lineRange, pipes) { return moveToRow(after: lineRange, ns, columns: columns, createAt: nil) }
            // The pipe that ends the cell the caret is in; the next cell follows it.
            if let end = pipes.firstIndex(where: { $0 >= location }), end + 1 < pipes.count {
                return select(cellBetween: pipes[end], pipes[end + 1], ns)
            }
            return moveToRow(after: lineRange, ns, columns: columns, createAt: lineRange)
        case .backtab:
            if isSeparator(ns, lineRange, pipes) { return nil }
            let current = (pipes.firstIndex(where: { $0 >= location }) ?? pipes.count) - 1
            if current >= 1 { return select(cellBetween: pipes[current - 1], pipes[current], ns) }
            // First cell: the last cell of the row above (skipping the separator).
            var row = previousLine(before: lineRange, ns)
            if let r = row, let p = pipePositions(ns, r), isSeparator(ns, r, p) { row = previousLine(before: r, ns) }
            guard let r = row, let p = pipePositions(ns, r), p.count >= 2 else { return nil }
            return select(cellBetween: p[p.count - 2], p[p.count - 1], ns)
        case .newline:
            if isSeparator(ns, lineRange, pipes) { return nil }
            let cells = cellTexts(ns, pipes)
            if cells.allSatisfy({ $0.isEmpty }) {
                // An empty row ends the table.
                return Edit(range: lineRange, replacement: "", selection: NSRange(location: lineRange.location, length: 0))
            }
            let blank = "|" + String(repeating: "  |", count: columns)
            let isHeader = next.map { isSeparator(ns, $0, pipePositions(ns, $0) ?? []) } ?? false
            let anchor = isHeader ? next! : lineRange
            let at = NSMaxRange(anchor)
            return Edit(range: NSRange(location: at, length: 0), replacement: "\n" + blank,
                        selection: NSRange(location: at + 3, length: 0))
        }
    }

    // MARK: Helpers

    private static func contentRange(_ line: NSRange, _ ns: NSString) -> NSRange {
        var end = NSMaxRange(line)
        while end > line.location, [0x0A, 0x0D].contains(ns.character(at: end - 1)) { end -= 1 }
        return NSRange(location: line.location, length: end - line.location)
    }

    private static func nextLine(after line: NSRange, _ ns: NSString) -> NSRange? {
        var start = NSMaxRange(line)
        while start < ns.length, [0x0A, 0x0D].contains(ns.character(at: start)) { start += 1 }
        guard start < ns.length, start > NSMaxRange(line) else { return nil }
        return contentRange(ns.lineRange(for: NSRange(location: start, length: 0)), ns)
    }

    private static func previousLine(before line: NSRange, _ ns: NSString) -> NSRange? {
        guard line.location > 0 else { return nil }
        return contentRange(ns.lineRange(for: NSRange(location: line.location - 1, length: 0)), ns)
    }

    /// ⇧⇥ in table source: back one cell. False when the caret isn't in a table.
    static func applyBacktab(to textView: NSTextView) -> Bool {
        let selection = textView.selectedRange()
        guard let edit = edit(.backtab, in: textView.string, at: selection.location),
              !MarkdownDetection.isInsideCodeBlock(location: selection.location, in: textView.string) else { return false }
        textView.setSelectedRange(edit.selection)
        textView.scrollRangeToVisible(edit.selection)
        return true
    }

    /// Absolute positions of the row's unescaped pipes; nil unless the row
    /// starts with one (after indentation).
    private static func pipePositions(_ ns: NSString, _ line: NSRange) -> [Int]? {
        var positions: [Int] = []
        var i = line.location
        let end = NSMaxRange(line)
        while i < end, [0x20, 0x09].contains(ns.character(at: i)) { i += 1 }
        guard i < end, ns.character(at: i) == 0x7C else { return nil }
        while i < end {
            let c = ns.character(at: i)
            if c == 0x5C { i += 2; continue }
            if c == 0x7C { positions.append(i) }
            i += 1
        }
        // A trailing pipe is optional in GFM; the row is then open on the right.
        if let last = positions.last {
            var tail = last + 1
            while tail < end, [0x20, 0x09].contains(ns.character(at: tail)) { tail += 1 }
            if tail < end { positions.append(end) }
        }
        return positions
    }

    private static func cellTexts(_ ns: NSString, _ pipes: [Int]) -> [String] {
        (0..<(pipes.count - 1)).map {
            ns.substring(with: NSRange(location: pipes[$0] + 1, length: pipes[$0 + 1] - pipes[$0] - 1))
                .trimmingCharacters(in: .whitespaces)
        }
    }

    private static func isSeparator(_ ns: NSString, _ line: NSRange, _ pipes: [Int]) -> Bool {
        guard pipes.count >= 2 else { return false }
        return cellTexts(ns, pipes).allSatisfy { cell in
            !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" } && cell.contains("-")
        }
    }

    /// Selects a cell's text (or parks the caret after its leading space when empty).
    private static func select(cellBetween open: Int, _ close: Int, _ ns: NSString) -> Edit {
        var start = open + 1
        var end = close
        while start < end, ns.character(at: start) == 0x20 { start += 1 }
        while end > start, ns.character(at: end - 1) == 0x20 { end -= 1 }
        if start == end { start = min(open + 2, close); end = start }
        return Edit(range: NSRange(location: 0, length: 0), replacement: "", selection: NSRange(location: start, length: end - start))
    }

    /// First cell of the row after `line` (skipping the separator); with
    /// `createAt`, a new row is added when there is none.
    private static func moveToRow(after line: NSRange, _ ns: NSString, columns: Int, createAt: NSRange?) -> Edit? {
        var row = nextLine(after: line, ns)
        if let r = row, let p = pipePositions(ns, r), isSeparator(ns, r, p) { row = nextLine(after: r, ns) }
        if let r = row, let p = pipePositions(ns, r), p.count >= 2 { return select(cellBetween: p[0], p[1], ns) }
        guard let anchor = createAt else { return nil }
        let blank = "|" + String(repeating: "  |", count: columns)
        let at = NSMaxRange(anchor)
        return Edit(range: NSRange(location: at, length: 0), replacement: "\n" + blank,
                    selection: NSRange(location: at + 3, length: 0))
    }
}
