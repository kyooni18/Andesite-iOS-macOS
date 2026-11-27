import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import MarkdownEngine

/// Opens the table editor inline, over the table's source in the editor. Done
/// writes the table back as one replacement of its source.
@MainActor
enum TableEditorPresenter {
    /// Opens the editor for the table the caret is in, if there is one.
    static func editTable(in textView: NSTextView) {
        guard textView.isEditable,
              let located = MarkdownTable.locate(at: textView.selectedRange().location, in: textView.string) else { return }
        present(located, on: textView)
    }

    /// Shows the editor inline, over the table's source in the text view.
    /// Done writes the table back; Cancel leaves the text as it was.
    static func present(_ located: MarkdownTable.Located, on textView: NSTextView) {
        guard let rect = sourceRect(of: located.range, in: textView) else { return }
        var close: () -> Void = {}
        let editor = TableEditorView(
            table: located.table,
            onDone: { [weak textView] table in
                close()
                guard let textView else { return }
                write(table, replacing: located, in: textView)
            },
            onCancel: { close() })
        #if os(macOS)
        let host = NSHostingView(rootView: editor)
        host.frame = rect
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        textView.addSubview(host)
        close = { [weak host] in host?.removeFromSuperview() }
        #else
        let host = UIHostingController(rootView: editor)
        host.view.frame = rect
        host.view.backgroundColor = .systemBackground
        textView.addSubview(host.view)
        close = { [weak host] in host?.view.removeFromSuperview() }
        #endif
    }

    /// The text view's rect of `range`, full width, tall enough for the editor.
    private static func sourceRect(of range: NSRange, in textView: NSTextView) -> CGRect? {
        #if os(macOS)
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return nil }
        #else
        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        #endif
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let origin = textView.textContainerOrigin
        let lines = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
        let width = textView.bounds.width - 2 * origin.x
        return CGRect(x: origin.x, y: lines.minY + origin.y, width: width, height: max(lines.height, minimumEditorHeight))
    }

    /// Room for the header bar, a few rows and the add buttons.
    private static let minimumEditorHeight: CGFloat = 260

    /// Replaces the table's source with the edited table. Skipped when the
    /// text under the table has changed since it was located.
    static func write(_ table: MarkdownTable, replacing located: MarkdownTable.Located, in textView: NSTextView) {
        let text = textView.string as NSString
        guard NSMaxRange(located.range) <= text.length,
              text.substring(with: located.range) == located.source else { return }
        let markdown = table.markdown()
        let selection = NSRange(location: located.range.location + (markdown as NSString).length, length: 0)
        EditorFormatting.perform(MarkdownEdit(range: located.range, replacement: markdown, selection: selection), on: textView)
    }
}

#if os(macOS)
/// The "Edit Table…" menu item's target: AppKit calls it with the sender, so
/// it needs the text view, as `ChecklistInserter` does.
@MainActor
final class TableEditAction: NSObject {
    static let shared = TableEditAction()
    weak var textView: NSTextView?

    @objc func editTable(_ sender: Any?) {
        guard let textView else { return }
        TableEditorPresenter.editTable(in: textView)
    }
}
#endif
