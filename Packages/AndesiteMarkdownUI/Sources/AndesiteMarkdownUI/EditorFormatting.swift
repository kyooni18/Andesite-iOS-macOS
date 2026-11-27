#if os(macOS)
import AppKit
#else
import UIKit
#endif
import MarkdownEngine

/// Formatting commands on the editor's text view, the same on the Mac and
/// iOS: the engine's own command where it has one (they keep wiki links'
/// hidden identifiers intact), otherwise `MarkdownFormatting`'s edit,
/// applied as the smallest change so nothing else on the line is rewritten.
@MainActor
enum EditorFormatting {
    static func engineSelector(for format: MarkdownFormat) -> Selector? {
        let name: String? = switch format {
        case .bold: "didMarkdownBold:"
        case .italic: "didMarkdownItalic:"
        case .underline: "didMarkdownUnderline:"
        case .strikethrough: "didMarkdownStrikethrough:"
        case .highlight: "didMarkdownHighlight:"
        case .code: "didMarkdownInlineCode:"
        case .link: "didMarkdownLink:"
        case .quote: "didMarkdownBlockquote:"
        default: nil
        }
        return name.map(NSSelectorFromString)
    }

    static func apply(_ format: MarkdownFormat, to textView: NSTextView) {
        guard textView.isEditable else { return }
        #if !os(macOS)
        if textView.markedTextRange != nil { textView.unmarkText() }
        #endif
        if let selector = engineSelector(for: format),
           let coordinator = textView.delegate as? NSObject, coordinator.responds(to: selector) {
            coordinator.perform(selector, with: nil)
            return
        }
        let text = textView.string
        perform(MarkdownFormatting.edit(format, in: text, selection: textView.selectedRange()), on: textView)
    }

    /// A keyboard-toolbar action: the same commands, plus the ones only the
    /// toolbar has (heading levels, embeds, code blocks, table presets).
    static func apply(_ action: ToolbarAction, to textView: NSTextView) {
        if let format = action.markdownFormat {
            apply(format, to: textView)
            return
        }
        guard textView.isEditable else { return }
        #if !os(macOS)
        if textView.markedTextRange != nil { textView.unmarkText() }
        #endif
        guard let edit = action.edit(in: textView.string, selection: textView.selectedRange()) else { return }
        perform(edit, on: textView)
    }

    /// Applies `edit` as its smallest difference (common ends kept).
    static func perform(_ edit: MarkdownEdit, on textView: NSTextView) {
        let old = textView.string as NSString
        let oldPart = old.substring(with: edit.range) as NSString
        let newPart = edit.replacement as NSString
        var prefix = 0
        while prefix < oldPart.length, prefix < newPart.length,
              oldPart.character(at: prefix) == newPart.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < oldPart.length - prefix, suffix < newPart.length - prefix,
              oldPart.character(at: oldPart.length - 1 - suffix) == newPart.character(at: newPart.length - 1 - suffix) {
            suffix += 1
        }
        let range = NSRange(location: edit.range.location + prefix, length: oldPart.length - prefix - suffix)
        let replacement = newPart.substring(with: NSRange(location: prefix, length: newPart.length - prefix - suffix))
        if range.length > 0 || !replacement.isEmpty {
            guard textView.shouldChangeText(in: range, replacementString: replacement),
                  let storage = textView.mdTextStorage else { return }
            storage.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
        }
        textView.setSelectedRange(edit.selection)
        textView.scrollRangeToVisible(edit.selection)
    }
}
