#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import MarkdownEngine

@MainActor
final class CodeBlockSelectionTests: XCTestCase {
    private func makeCoordinator() -> NativeTextViewCoordinator {
        NativeTextViewCoordinator(
            text: .constant(""), fontName: "", fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil,
            onInlineSelectionChange: nil
        )
    }

    func testRebuildReplacesCodeCacheBeforeScrollRefresh() throws {
        let coordinator = makeCoordinator()
        let textView = NSTextView(usingTextLayoutManager: true)
        let longDocument = "```swift\n" + String(repeating: "x", count: 9031) + "\n```"
        coordinator.rebuildTextStorageAndStyle(textView, from: longDocument)
        XCTAssertEqual(coordinator.cachedCodeBlockTokens.count, 1)

        // All the old ranges would still fit this equal-length document.
        coordinator.rebuildTextStorageAndStyle(textView, from: String(repeating: "a", count: longDocument.utf16.count))
        XCTAssertTrue(coordinator.cachedCodeBlockTokens.isEmpty)
        XCTAssertNil(coordinator.lastCodeSelKey)

        let shortCode = "```swift\nprint(1)\n```"
        coordinator.rebuildTextStorageAndStyle(textView, from: shortCode)
        let token = try XCTUnwrap(coordinator.cachedCodeBlockTokens.first?.token)
        XCTAssertTrue((textView.string as NSString).substring(with: token.contentRange).contains("print(1)"))
        coordinator.configuration.rawSourceMode = true
        coordinator.rebuildTextStorageAndStyle(textView, from: shortCode)
        XCTAssertTrue(coordinator.cachedCodeBlockTokens.isEmpty)
    }

    func testScrollRefreshRejectsStaleRangesAndReentrantCalls() {
        let coordinator = makeCoordinator()
        let textView = NSTextView(usingTextLayoutManager: true)
        let source = "```swift\n" + String(repeating: "x", count: 9031) + "\n```"
        coordinator.cachedCodeBlockTokens = coordinator.parsedDocument(for: source).codeBlockTokensWithIndices
        textView.string = String(repeating: "a", count: 33)
        coordinator.didEnsureLayoutForCurrentDocument = true
        var emissions = 0
        coordinator.onCodeBlockSelectionChange = { selections in
            emissions += 1
            XCTAssertTrue(selections.isEmpty)
            coordinator.updateCodeBlockSelection(textView: textView)
        }
        coordinator.isRebuildingDocument = true
        coordinator.updateCodeBlockSelection(textView: textView)
        XCTAssertEqual(emissions, 0)
        coordinator.isRebuildingDocument = false
        coordinator.updateCodeBlockSelection(textView: textView)
        XCTAssertEqual(emissions, 1)
    }
}
#endif
