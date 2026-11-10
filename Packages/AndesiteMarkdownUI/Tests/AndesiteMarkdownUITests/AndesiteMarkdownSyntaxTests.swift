import XCTest
@testable import AndesiteMarkdownUI

final class AndesiteMarkdownSyntaxTests: XCTestCase {
    func testAliasesAreRenderedAndSavedWithTargetPreserved() {
        let source = "See [[Projects/Plan#Goals|계획]] and [[Plan|Roadmap]]."
        let engine = AndesiteMarkdownSyntax.forEngine(source)
        XCTAssertEqual(engine, "See [[계획|Projects/Plan#Goals]] and [[Roadmap|Plan]].")
        XCTAssertEqual(AndesiteMarkdownSyntax.fromEngine(engine), source)
        // Characters outside the BMP on a converted line survive (they used to become U+FFFD).
        XCTAssertEqual(AndesiteMarkdownSyntax.forEngine("😀 [[Plan|계획]] 🎉\u{2028}x"), "😀 [[계획|Plan]] 🎉\u{2028}x")
    }

    func testEmbedsCodeAndTagsAreNotConverted() {
        let source = """
        ---
        tags: [swift, notes]
        aliases: ["A", "B"]
        ---
        # Heading
        #project/task paragraph ^paragraph-id
        [[#^local]] ![[images/cat.png|300]]
        `[[not-a-link|code]]` and \\[[escaped|token]]
            [[indented|sample]]
        ```markdown
        [[inside-fence|literal]]
        ```
        [[A#Section|Label]]
        """
        let transformed = AndesiteMarkdownSyntax.forEngine(source)
        XCTAssertTrue(transformed.contains("[[Label|A#Section]]"))
        XCTAssertTrue(transformed.contains("![[images/cat.png|300]]"))
        XCTAssertTrue(transformed.contains("[[inside-fence|literal]]"))
        XCTAssertTrue(transformed.contains("#project/task paragraph ^paragraph-id"))
        XCTAssertEqual(AndesiteMarkdownSyntax.fromEngine(transformed), source)
    }

    func testUnicodeEmptyAndMalformedRemainLossless() {
        let samples = [
            "", "[[noalias]]", "[[|alias]]", "[[target|]]",
            "[[a|b|c]]", "before [[한글|표시]] after",
            """
            ~~~
            [[will|not-change]]
            ~~~
            """,
            "![[image|300]]",
            "hello\r\n[[Target|표시]]\r\n",
        ]
        for source in samples {
            XCTAssertEqual(
                AndesiteMarkdownSyntax.fromEngine(AndesiteMarkdownSyntax.forEngine(source)),
                source
            )
        }
    }
}

final class InlineTagsTests: XCTestCase {
    func testTagsAreFoundLikeObsidian() {
        let text = """
        # Heading
        #음질 #음향 and #nested/tag-1, not a#b, x.com/#y, #2024 or `#code`.
        ```
        #fenced
        ```
        """
        XCTAssertEqual(InlineTags.matches(in: text).map(\.name), ["음질", "음향", "nested/tag-1"])
        let source = text as NSString
        XCTAssertEqual(InlineTags.matches(in: text).map { source.substring(with: $0.range) }, ["#음질", "#음향", "#nested/tag-1"])
    }
}
