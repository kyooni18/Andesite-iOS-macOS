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
import SwiftUI
import UIKit
import MarkdownEngine

/// The Mac's editor engine hosted on iOS.
@MainActor
final class EngineEditorIOSTests: XCTestCase {
    private final class Box {
        var text: String
        var view: UITextView?
        init(_ text: String) { self.text = text }
    }

    private func host(_ source: String) throws -> (Box, UITextView, UIWindow) {
        let box = Box(source)
        let editor = NativeTextViewWrapper(text: Binding(get: { box.text }, set: { box.text = $0 }),
                                           onTextView: { box.view = $0 })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: editor)
        window.makeKeyAndVisible()
        settle()
        return (box, try XCTUnwrap(box.view), window)
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }

    func testStylingNeverChangesTheSource() throws {
        let source = "# Title\n\nSome **bold** and [[Link]] #tag\n\n- [ ] Task\n\n```swift\nlet x = 1\n```\n"
        let (box, view, window) = try host(source)
        _ = window
        XCTAssertEqual(view.text, source)
        XCTAssertEqual(box.text, source)
        let title = view.textStorage.attribute(.font, at: 2, effectiveRange: nil) as? UIFont
        let body = view.textStorage.attribute(.font, at: 10, effectiveRange: nil) as? UIFont
        XCTAssertGreaterThan(title?.pointSize ?? 0, body?.pointSize ?? 0)
    }

    /// The syllable being composed reaches the note (so pausing saves it)
    /// without ending the composition.
    func testKoreanCompositionReachesTheNoteWithoutEndingIt() throws {
        let (box, view, window) = try host("메모 ")
        _ = window
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: 3, length: 0)
        for jamo in ["ㅎ", "하", "한"] {
            view.setMarkedText(jamo, selectedRange: NSRange(location: 1, length: 0))
            settle()
            XCTAssertEqual(box.text, "메모 " + jamo)
            XCTAssertNotNil(view.markedTextRange, "the composition was interrupted")
        }
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        settle()
        XCTAssertEqual(box.text, "메모 ", "a deleted composition stayed in the note")
        view.setMarkedText("글", selectedRange: NSRange(location: 1, length: 0))
        view.unmarkText()
        settle()
        XCTAssertEqual(box.text, "메모 글")
    }

    func testFormattingIsOneUndoStep() throws {
        let (box, view, window) = try host("plain word")
        _ = window
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: 6, length: 4)
        EditorFormatting.apply(.bold, to: view)
        settle()
        XCTAssertEqual(box.text, "plain **word**")
        view.undoManager?.undo()
        settle()
        XCTAssertEqual(box.text, "plain word")
    }

    func testFloatingFindReplacesAllInOneUndoStepAndRespectsReadMode() throws {
        let source = "🌋 note [[Link]] note"
        let (box, view, window) = try host(source)
        _ = window
        let navigator = MarkdownEditorNavigator()
        navigator.attach(to: view)
        XCTAssertEqual(navigator.find("note").total, 2)
        _ = navigator.replaceMatch("note", with: "memo", all: true)
        settle()
        XCTAssertEqual(box.text, "🌋 memo [[Link]] memo")
        view.undoManager?.undo()
        settle()
        XCTAssertEqual(box.text, source)
        view.isEditable = false
        _ = navigator.replaceMatch("note", with: "memo", all: true)
        XCTAssertEqual(box.text, source)
    }
}
#endif

#if os(macOS)
import AppKit
import SwiftUI

/// The Mac editor, hosted in an offscreen window.
@MainActor
final class EngineEditorMacTests: XCTestCase {
    private final class Box { var text: String; init(_ text: String) { self.text = text } }

    /// A pause mid-word must not leave the last Hangul syllable unsaved: it
    /// reaches the note while still being composed, and the composition
    /// carries on.
    func testKoreanCompositionReachesTheNoteWithoutEndingIt() throws {
        let box = Box("메모 ")
        let editor = SegnoMarkdownEditor(text: Binding(get: { box.text }, set: { box.text = $0 }))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: editor)
        settle()
        let view = try XCTUnwrap(textView(in: window.contentView!))
        window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 3, length: 0))
        let none = NSRange(location: NSNotFound, length: 0)
        for jamo in ["ㅎ", "하", "한"] {
            view.setMarkedText(jamo, selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
            settle()
            XCTAssertEqual(box.text, "메모 " + jamo)
            XCTAssertTrue(view.hasMarkedText(), "the composition was interrupted")
        }
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none)
        settle()
        XCTAssertEqual(box.text, "메모 ", "a deleted composition stayed in the note")
        view.setMarkedText("글", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        view.insertText("글", replacementRange: none)
        settle()
        XCTAssertEqual(box.text, "메모 글")
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }

    private func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView { return text }
        return view.subviews.lazy.compactMap(textView(in:)).first
    }
}
#endif
