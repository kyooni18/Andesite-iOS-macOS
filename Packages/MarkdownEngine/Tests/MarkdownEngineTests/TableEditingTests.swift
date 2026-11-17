import XCTest
@testable import MarkdownEngine

final class TableEditingTests: XCTestCase {
    private let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"

    func testTabMovesToNextCellAndSelectsIt() {
        let edit = MarkdownTableEditing.edit(.tab, in: table, at: 3)   // inside "A"
        XCTAssertEqual(edit?.selection, NSRange(location: 6, length: 1)) // "B"
    }

    func testTabInLastCellSkipsSeparatorToBodyRow() {
        let edit = MarkdownTableEditing.edit(.tab, in: table, at: 7)   // inside "B"
        XCTAssertEqual(edit?.selection, NSRange(location: 26, length: 1)) // "1"
    }

    func testTabInLastRowAddsARow() {
        let at = (table as NSString).length - 2
        let edit = MarkdownTableEditing.edit(.tab, in: table, at: at)
        XCTAssertEqual(edit?.replacement, "\n|  |  |")
    }

    func testNewlineOnHeaderInsertsRowAfterSeparator() {
        let edit = MarkdownTableEditing.edit(.newline, in: "| A | B |\n| --- | --- |\n", at: 3)
        XCTAssertEqual(edit?.range.location, 23)
        XCTAssertEqual(edit?.replacement, "\n|  |  |")
    }

    func testNonTableLinesAreLeftAlone() {
        XCTAssertNil(MarkdownTableEditing.edit(.tab, in: "plain text", at: 3))
    }

    func testBacktabGoesToPreviousCellAndAcrossRows() {
        // "B" -> "A"
        XCTAssertEqual(MarkdownTableEditing.edit(.backtab, in: table, at: 7)?.selection, NSRange(location: 2, length: 1))
        // First body cell "1" -> header's last cell "B", skipping the separator.
        XCTAssertEqual(MarkdownTableEditing.edit(.backtab, in: table, at: 26)?.selection, NSRange(location: 6, length: 1))
    }
}
