#if os(macOS)
import AppKit

/// The editor's right-click menu gets a Format submenu, as in Notes. The
/// commands are the engine's own (they keep wiki links' hidden identifiers
/// intact, which rewriting the text would not); the checklist only inserts.
@MainActor
enum FormatContextMenu {
    static func build(_ menu: NSMenu, selection: NSRange, textView: NSTextView?) -> NSMenu {
        guard let textView, textView.isEditable, let coordinator = textView.delegate as? NSObject else { return menu }
        let format = NSMenu(title: MarkdownFormat.menuTitle)
        func add(_ title: String, _ image: String, _ selector: String, tag: Int = 0, target: AnyObject? = nil) {
            let selector = NSSelectorFromString(selector)
            let target = target ?? coordinator
            guard target.responds(to: selector) else { return }
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = target
            item.tag = tag
            item.image = NSImage(systemSymbolName: image, accessibilityDescription: nil)
            format.addItem(item)
        }
        add(MarkdownFormat.bold.title, "bold", "didMarkdownBold:")
        add(MarkdownFormat.italic.title, "italic", "didMarkdownItalic:")
        add(MarkdownFormat.strikethrough.title, "strikethrough", "didMarkdownStrikethrough:")
        add(MarkdownFormat.highlight.title, "highlighter", "didMarkdownHighlight:")
        add(MarkdownFormat.code.title, MarkdownFormat.code.systemImage, "didMarkdownInlineCode:")
        format.addItem(.separator())
        for level in 1...3 {
            add(String(localized: "Heading \(level)", bundle: .module), "textformat.size", "didMarkdownHeading:", tag: level)
        }
        add(MarkdownFormat.bulletList.title, "list.bullet", "didMarkdownUnorderedList:")
        add(MarkdownFormat.numberedList.title, "list.number", "didMarkdownOrderedList:")
        add(MarkdownFormat.checklist.title, "checklist", "insertChecklist:", target: ChecklistInserter.shared)
        ChecklistInserter.shared.textView = textView
        add(MarkdownFormat.quote.title, "text.quote", "didMarkdownBlockquote:")
        add(String(localized: "Code Block", bundle: .module), "curlybraces", "didMarkdownCodeBlock:")
        format.addItem(.separator())
        add(MarkdownFormat.link.title, "link", "didMarkdownLink:")
        add(String(localized: "Divider", bundle: .module), "minus", "didMarkdownHorizontalRule:")

        let item = NSMenuItem(title: MarkdownFormat.menuTitle, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
        item.submenu = format
        // After Cut, Copy and Paste, where Notes puts its formatting.
        let paste = menu.items.lastIndex { $0.action == #selector(NSText.paste(_:)) || $0.action == NSSelectorFromString("pasteAsPlainText:") }
        if let paste, let separator = menu.items[(paste + 1)...].firstIndex(where: \.isSeparatorItem) {
            menu.insertItem(item, at: separator + 1)
            menu.insertItem(.separator(), at: separator + 2)
        } else {
            menu.addItem(.separator())
            menu.addItem(item)
        }
        return menu
    }
}

/// "- [ ] " at the start of each selected line that isn't a task yet; an
/// insertion only, so nothing on the line is rewritten.
@MainActor
final class ChecklistInserter: NSObject {
    static let shared = ChecklistInserter()
    weak var textView: NSTextView?

    @objc func insertChecklist(_ sender: Any?) {
        guard let textView else { return }
        let text = textView.string as NSString
        let lines = text.lineRange(for: textView.selectedRange())
        var starts: [Int] = []
        text.enumerateSubstrings(in: lines, options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            starts.append(range.location)
        }
        if starts.isEmpty { starts = [lines.location] }
        textView.undoManager?.beginUndoGrouping()
        for start in starts.reversed() {
            let rest = text.substring(from: start)
            let indent = rest.prefix { $0 == " " || $0 == "\t" }
            let body = rest.dropFirst(indent.count)
            if body.hasPrefix("- [ ] ") || body.hasPrefix("- [x] ") || body.hasPrefix("- [X] ") { continue }
            let at = NSRange(location: start + indent.utf16.count, length: 0)
            let isBullet = body.hasPrefix("- ") || body.hasPrefix("* ")
            let insert = isBullet ? "[ ] " : "- [ ] "
            let target = isBullet ? NSRange(location: at.location + 2, length: 0) : at
            if textView.shouldChangeText(in: target, replacementString: insert) {
                textView.insertText(insert, replacementRange: target)
            }
        }
        textView.undoManager?.endUndoGrouping()
    }
}
#endif
