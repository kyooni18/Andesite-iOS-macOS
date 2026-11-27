#if os(iOS)
import UIKit

/// The editor's edit menu on iOS, as in Notes: the system's actions, then a
/// Format menu (text styles as a row of icons, then paragraph styles,
/// links and indentation). Also the formatting keyboard shortcuts.
@MainActor
enum FormatEditMenu {
    static func menu(for textView: UITextView, suggested: [UIMenuElement]) -> UIMenu? {
        guard textView.isEditable else { return nil }
        func action(_ format: MarkdownFormat) -> UIAction {
            UIAction(title: format.title, image: UIImage(systemName: format.systemImage)) { [weak textView] _ in
                guard let textView else { return }
                EditorFormatting.apply(format, to: textView)
            }
        }
        let groups = MarkdownFormat.menuGroups
        // The system's rich-text Format menu would apply fonts, not Markdown.
        var tableItems: [UIMenuElement] = []
        if MarkdownTable.locate(at: textView.selectedRange().location, in: textView.string) != nil {
            tableItems.append(UIAction(title: String(localized: "Edit Table…", bundle: .module), image: UIImage(systemName: "tablecells")) { [weak textView] _ in
                guard let textView else { return }
                TableEditorPresenter.editTable(in: textView)
            })
        }
        let actions = suggested.filter {
            let id = ($0 as? UIMenu)?.identifier
            return id != .format && id != .textStyle
        } + tableItems
        switch EditorMenuStyle.current {
        case .flat:
            return UIMenu(children: actions + groups.map { UIMenu(options: .displayInline, children: $0.map(action)) })
        case .iconRow:
            let clipboard: [UIAction] = [
                UIAction(title: String(localized: "Cut", bundle: .module), image: UIImage(systemName: "scissors")) { [weak textView] _ in textView?.cut(nil) },
                UIAction(title: String(localized: "Copy", bundle: .module), image: UIImage(systemName: "doc.on.doc")) { [weak textView] _ in textView?.copy(nil) },
                UIAction(title: String(localized: "Paste", bundle: .module), image: UIImage(systemName: "doc.on.clipboard")) { [weak textView] _ in textView?.paste(nil) },
            ]
            let row = UIMenu(options: [.displayInline, .displayAsPalette], children: clipboard + (groups.first ?? []).map(action))
            let rest = UIMenu(title: MarkdownFormat.menuTitle, image: UIImage(systemName: "textformat"),
                              children: groups.dropFirst().map { UIMenu(options: .displayInline, children: $0.map(action)) })
            // The row carries Cut, Copy and Paste; keep the system's other actions.
            let others = actions.filter { ($0 as? UIMenu)?.identifier != .standardEdit }
            return UIMenu(children: [row] + others + [rest])
        case .submenu:
            let menus = groups.enumerated().map { index, formats in
                UIMenu(options: index == 0 ? [.displayInline, .displayAsPalette] : .displayInline, children: formats.map(action))
            }
            let format = UIMenu(title: MarkdownFormat.menuTitle, image: UIImage(systemName: "textformat"), children: menus)
            return UIMenu(children: actions + [format])
        }
    }

    static let keyCommands: [UIKeyCommand] = {
        let commands: [(String, UIKeyModifierFlags, MarkdownFormat)] = [
            ("k", .command, .link),
            ("k", [.command, .shift], .wikiLink),
            ("e", .command, .code),
            ("l", .command, .checklist),
            ("u", .command, .underline),
            ("x", [.command, .shift], .strikethrough),
            ("h", [.command, .shift], .highlight),
            ("h", [.command, .alternate], .heading),
            ("]", [.command, .alternate], .indent),
            ("[", [.command, .alternate], .outdent),
        ]
        return commands.map { input, flags, format in
            let command = UIKeyCommand(title: format.title, action: #selector(UIResponder.paste(_:)), input: input,
                                       modifierFlags: flags, propertyList: format.rawValue)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }()
}
#endif
