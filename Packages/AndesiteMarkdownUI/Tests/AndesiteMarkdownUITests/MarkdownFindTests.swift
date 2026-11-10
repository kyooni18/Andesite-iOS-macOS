import XCTest
@testable import AndesiteMarkdownUI

final class MarkdownFindTests: XCTestCase {
    func testUnicodeOffsetsAndLiteralCaseInsensitiveMatches() {
        XCTAssertEqual(MarkdownFind.matches(in: "🌋 NOTE 한글 note", query: "note"),
                       [NSRange(location: 3, length: 4), NSRange(location: 11, length: 4)])
        XCTAssertEqual(MarkdownFind.matches(in: "a.b axb", query: "a.b"), [NSRange(location: 0, length: 3)])
        XCTAssertTrue(MarkdownFind.matches(in: "note", query: "").isEmpty)
    }

    func testNextAndPreviousWrapAndRetainTheCurrentMatch() {
        let matches = [NSRange(location: 3, length: 4), NSRange(location: 11, length: 4)]
        XCTAssertEqual(MarkdownFind.index(in: matches, selection: matches[0], step: -1), 1)
        XCTAssertEqual(MarkdownFind.index(in: matches, selection: matches[1], step: 1), 0)
        XCTAssertEqual(MarkdownFind.index(in: matches, selection: matches[1], step: 0), 1)
        XCTAssertEqual(MarkdownFind.index(in: matches, selection: NSRange(location: 8, length: 0), step: 0), 1)
        XCTAssertNil(MarkdownFind.index(in: [], selection: matches[0], step: 1))
    }
}
