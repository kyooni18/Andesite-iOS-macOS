import XCTest
@testable import AndesiteMarkdownUI

final class MarkdownTableTests: XCTestCase {
    private let source = "| Name | Qty |\n| :-- | --: |\n| a \\| b | 2 |"

    func testParsesAndWritesBackTheSameSource() throws {
        let table = try XCTUnwrap(MarkdownTable(lines: source.components(separatedBy: "\n")))
        XCTAssertEqual(table.header, ["Name", "Qty"])
        XCTAssertEqual(table.alignments, [.left, .right])
        XCTAssertEqual(table.rows, [["a | b", "2"]])
        XCTAssertEqual(table.markdown(), source)
    }

    func testLocatesTheTableAroundTheCaret() throws {
        let text = "Intro\n\n\(source)\n\nOutro"
        let caret = (text as NSString).range(of: "2 |").location
        let located = try XCTUnwrap(MarkdownTable.locate(at: caret, in: text))
        XCTAssertEqual(located.source, source)
        XCTAssertNil(MarkdownTable.locate(at: 0, in: text))
    }

    func testEditsKeepTheGridRectangular() {
        var table = MarkdownTable(header: ["A", "B"], alignments: [.none, .none], rows: [["1", "2"]])
        table.insertColumn(at: 1)
        table.insertRow(at: 1)
        XCTAssertEqual(table.header, ["A", "", "B"])
        XCTAssertEqual(table.rows, [["1", "", "2"], ["", "", ""]])
        table.removeColumn(at: 0)
        table.removeColumn(at: 0)
        table.removeColumn(at: 0) // the last column stays
        XCTAssertEqual(table.columnCount, 1)
        XCTAssertEqual(table.rows.map(\.count), [1, 1])
    }
}
