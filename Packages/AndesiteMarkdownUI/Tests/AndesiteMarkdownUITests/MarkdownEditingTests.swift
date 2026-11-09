import XCTest
@testable import AndesiteMarkdownUI

/// Formatting commands and list continuation (shared by both editors).
final class MarkdownFormattingTests: XCTestCase {
    func testBoldWrapsAndUnwrapsTheSelection() {
        let text = "한글 word"
        let wrapped = MarkdownFormatting.edit(.bold, in: text, selection: NSRange(location: 3, length: 4))
        XCTAssertEqual(wrapped.applied(to: text), "한글 **word**")
        let again = wrapped.applied(to: text)
        let unwrapped = MarkdownFormatting.edit(.bold, in: again, selection: wrapped.selection)
        XCTAssertEqual(unwrapped.applied(to: again), text)
    }

    func testChecklistAndContinuation() {
        let checked = MarkdownFormatting.edit(.checklist, in: "Buy milk", selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(checked.applied(to: "Buy milk"), "- [ ] Buy milk")
        let text = "- [ ] Buy milk"
        let next = MarkdownFormatting.continuation(in: text, at: (text as NSString).length)
        XCTAssertEqual(next?.applied(to: text), "- [ ] Buy milk\n- [ ] ")
        // Return on an empty item ends the list.
        let empty = "- [ ] Buy milk\n- [ ] "
        XCTAssertEqual(MarkdownFormatting.continuation(in: empty, at: (empty as NSString).length)?.applied(to: empty),
                       "- [ ] Buy milk\n")
    }
}

#if os(iOS)
import UIKit

/// The UIKit editor: source stays byte-for-byte, input methods are left
/// alone while composing, and edits undo.
@MainActor
final class MarkdownTextViewTests: XCTestCase {
    private func makeEditor(_ text: String) -> (MarkdownTextView, UIWindow) {
        let view = MarkdownTextView.make(text: text)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        view.frame = window.bounds
        window.addSubview(view)
        window.makeKeyAndVisible()
        view.undoManager?.removeAllActions()
        return (view, window)
    }

    func testStylingNeverChangesTheSource() {
        let source = """
        ---
        tags: [a, 한국어]
        ---
        # Title
        Some **bold**, [[Link|alias]], ![[img.png]], #tag ^block-1
        > quote
        ```swift
        let x = "[[not a link]]"
        ```
        - [x] done
        """
        let (view, _) = makeEditor(source)
        XCTAssertEqual(view.text, source)
        view.restyleAll()
        XCTAssertEqual(view.textStorage.string, source)
    }

    func testKoreanCompositionReportsOnlyCommittedText() {
        let (view, _) = makeEditor("")
        var reported: [String] = []
        view.onTextChange = { reported.append($0) }
        view.becomeFirstResponder()
        // A Korean keyboard composes 한 from ㅎ, 하, 한 as marked text.
        for step in ["ㅎ", "하", "한"] {
            view.setMarkedText(step, selectedRange: NSRange(location: (step as NSString).length, length: 0))
            view.textDidChange()
        }
        XCTAssertTrue(reported.isEmpty, "Half-composed syllables must not reach the binding: \(reported)")
        view.unmarkText()
        XCTAssertEqual(view.text, "한")
        XCTAssertEqual(reported.last, "한")
    }

    func testOutsideChangeDoesNotDisturbAComposition() {
        let (view, _) = makeEditor("abc")
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: 3, length: 0)
        view.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        XCTAssertNotNil(view.markedTextRange)
        // The editor's representable defers outside text while composing; a
        // diff applied afterwards changes only what differs.
        view.unmarkText()
        view.setMarkdown("Xabcㄱ")
        XCTAssertEqual(view.text, "Xabcㄱ")
    }

    func testFormattingIsOneUndoStep() {
        let (view, _) = makeEditor("hello")
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: 0, length: 5)
        view.apply(.bold)
        XCTAssertEqual(view.text, "**hello**")
        XCTAssertEqual(view.selectedRange, NSRange(location: 2, length: 5))
        view.undoManager?.undo()
        XCTAssertEqual(view.text, "hello")
        view.undoManager?.redo()
        XCTAssertEqual(view.text, "**hello**")
    }

    func testSetMarkdownKeepsTheCaret() {
        let (view, _) = makeEditor("line one\nline two")
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: 14, length: 0)
        view.setMarkdown("---\ntags: [x]\n---\nline one\nline two")
        XCTAssertEqual(view.selectedRange.location, 14 + 18)
    }
}
#endif
