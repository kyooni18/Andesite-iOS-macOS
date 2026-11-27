#if os(macOS)
import AppKit

/// The editor's right-click menu gets a Format submenu, as in Notes. The
/// commands are the engine's own (they keep wiki links' hidden identifiers
/// intact, which rewriting the text would not); the checklist only inserts.
@MainActor
enum FormatContextMenu {
    static func build(_ menu: NSMenu, selection: NSRange, textView: NSTextView?) -> NSMenu {
        guard let textView, textView.isEditable, let coordinator = textView.delegate as? NSObject else { return menu }
        struct Entry { let title: String; let image: String; let selector: Selector; let tag: Int; let target: AnyObject }
        func entry(_ title: String, _ image: String, _ selector: String, tag: Int = 0, target: AnyObject? = nil) -> Entry? {
            let selector = NSSelectorFromString(selector)
            let target = target ?? coordinator
            guard target.responds(to: selector) else { return nil }
            return Entry(title: title, image: image, selector: selector, tag: tag, target: target)
        }
        ChecklistInserter.shared.textView = textView
        TableEditAction.shared.textView = textView
        let styles = [
            entry(MarkdownFormat.bold.title, "bold", "didMarkdownBold:"),
            entry(MarkdownFormat.italic.title, "italic", "didMarkdownItalic:"),
            entry(MarkdownFormat.underline.title, "underline", "didMarkdownUnderline:"),
            entry(MarkdownFormat.strikethrough.title, "strikethrough", "didMarkdownStrikethrough:"),
            entry(MarkdownFormat.highlight.title, "highlighter", "didMarkdownHighlight:"),
            entry(MarkdownFormat.code.title, MarkdownFormat.code.systemImage, "didMarkdownInlineCode:"),
        ].compactMap { $0 }
        let paragraphs = ((1...3).map {
            entry(String(localized: "Heading \($0)", bundle: .module), "textformat.size", "didMarkdownHeading:", tag: $0)
        } + [
            entry(MarkdownFormat.bulletList.title, "list.bullet", "didMarkdownUnorderedList:"),
            entry(MarkdownFormat.numberedList.title, "list.number", "didMarkdownOrderedList:"),
            entry(MarkdownFormat.checklist.title, "checklist", "insertChecklist:", target: ChecklistInserter.shared),
            entry(MarkdownFormat.quote.title, "text.quote", "didMarkdownBlockquote:"),
            entry(String(localized: "Code Block", bundle: .module), "curlybraces", "didMarkdownCodeBlock:"),
        ]).compactMap { $0 }
        let inserts = [
            entry(MarkdownFormat.link.title, "link", "didMarkdownLink:"),
            entry(String(localized: "Divider", bundle: .module), "minus", "didMarkdownHorizontalRule:"),
        ].compactMap { $0 }
        let tables = MarkdownTable.locate(at: selection.location, in: textView.string) == nil ? [] : [
            entry(String(localized: "Edit Table…", bundle: .module), "tablecells", "editTable:", target: TableEditAction.shared),
        ].compactMap { $0 }

        func menuItem(_ e: Entry) -> NSMenuItem {
            let item = NSMenuItem(title: e.title, action: e.selector, keyEquivalent: "")
            item.target = e.target
            item.tag = e.tag
            item.image = NSImage(systemSymbolName: e.image, accessibilityDescription: nil)
            return item
        }
        func items(_ groups: [[Entry]]) -> [NSMenuItem] {
            var result: [NSMenuItem] = []
            for group in groups where !group.isEmpty {
                if !result.isEmpty { result.append(.separator()) }
                result += group.map(menuItem)
            }
            return result
        }

        var added: [NSMenuItem]
        switch EditorMenuStyle.current {
        case .flat:
            added = items([styles, paragraphs, inserts, tables])
        case .iconRow:
            // One row of icons (Cut, Copy, Paste, then the text styles); the rest under Format.
            let row = IconRowItem(menu: menu, actions: [
                ("scissors", String(localized: "Cut", bundle: .module), #selector(NSText.cut(_:)), nil),
                ("doc.on.doc", String(localized: "Copy", bundle: .module), #selector(NSText.copy(_:)), nil),
                ("doc.on.clipboard", String(localized: "Paste", bundle: .module), #selector(NSText.paste(_:)), nil),
            ] + styles.map { ($0.image, $0.title, $0.selector, $0.target) })
            let rest = NSMenu(title: MarkdownFormat.menuTitle)
            for item in items([paragraphs, inserts, tables]) { rest.addItem(item) }
            let submenu = NSMenuItem(title: MarkdownFormat.menuTitle, action: nil, keyEquivalent: "")
            submenu.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
            submenu.submenu = rest
            // The row replaces the system's Cut, Copy and Paste.
            menu.items.filter { [#selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:))].contains($0.action ?? Selector(("none"))) }
                .forEach(menu.removeItem)
            menu.insertItem(row.item, at: 0)
            menu.insertItem(.separator(), at: 1)
            menu.insertItem(submenu, at: 2)
            return menu
        case .submenu:
            let format = NSMenu(title: MarkdownFormat.menuTitle)
            for item in items([styles, paragraphs, inserts, tables]) { format.addItem(item) }
            let item = NSMenuItem(title: MarkdownFormat.menuTitle, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
            item.submenu = format
            added = [item]
        }
        // After Cut, Copy and Paste, where Notes puts its formatting.
        let paste = menu.items.lastIndex { $0.action == #selector(NSText.paste(_:)) || $0.action == NSSelectorFromString("pasteAsPlainText:") }
        if let paste, let separator = menu.items[(paste + 1)...].firstIndex(where: \.isSeparatorItem) {
            for (offset, item) in (added + [.separator()]).enumerated() { menu.insertItem(item, at: separator + 1 + offset) }
        } else {
            menu.addItem(.separator())
            added.forEach(menu.addItem)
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

#if os(macOS)
/// A menu row of icon buttons. A button closes the menu, then sends its
/// action: to the editor's responder chain, or to the given target.
@MainActor
private final class IconRowItem: NSObject {
    typealias Action = (image: String, title: String, selector: Selector, target: AnyObject?)
    let item = NSMenuItem()
    private let actions: [Action]
    private weak var menu: NSMenu?

    init(menu: NSMenu, actions: [Action]) {
        self.actions = actions
        self.menu = menu
        super.init()
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        for (index, action) in actions.enumerated() {
            let button = NSButton(image: NSImage(systemSymbolName: action.image, accessibilityDescription: action.title) ?? NSImage(),
                                  target: self, action: #selector(fire(_:)))
            button.tag = index
            button.isBordered = false
            button.bezelStyle = .regularSquare
            button.toolTip = action.title
            button.widthAnchor.constraint(equalToConstant: 26).isActive = true
            button.heightAnchor.constraint(equalToConstant: 24).isActive = true
            stack.addArrangedSubview(button)
        }
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        item.view = stack
    }

    @objc private func fire(_ sender: NSButton) {
        let action = actions[sender.tag]
        menu?.cancelTracking()
        DispatchQueue.main.async {
            NSApp.sendAction(action.selector, to: action.target, from: nil)
        }
    }
}
#endif
