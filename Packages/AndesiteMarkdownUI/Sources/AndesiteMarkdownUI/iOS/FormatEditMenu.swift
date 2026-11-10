#if os(iOS)
import UIKit

/// The editor's edit menu on iOS, as in Notes: the system's actions, then a
/// Format menu (text styles as a row of icons, then paragraph styles,
/// links and indentation). Also the formatting keyboard shortcuts.
@MainActor
enum FormatEditMenu {
    static func menu(for textView: UITextView, suggested: [UIMenuElement]) -> UIMenu? {
        guard textView.isEditable else { return nil }
        let groups = MarkdownFormat.menuGroups.enumerated().map { index, formats in
            UIMenu(options: index == 0 ? [.displayInline, .displayAsPalette] : .displayInline,
                   children: formats.map { format in
                UIAction(title: format.title, image: UIImage(systemName: format.systemImage)) { [weak textView] _ in
                    guard let textView else { return }
                    EditorFormatting.apply(format, to: textView)
                }
            })
        }
        let format = UIMenu(title: MarkdownFormat.menuTitle, image: UIImage(systemName: "textformat"), children: groups)
        // The system's rich-text Format menu would apply fonts, not Markdown.
        let actions = suggested.filter {
            let id = ($0 as? UIMenu)?.identifier
            return id != .format && id != .textStyle
        }
        return UIMenu(children: actions + [format])
    }

    static let keyCommands: [UIKeyCommand] = {
        let commands: [(String, UIKeyModifierFlags, MarkdownFormat)] = [
            ("k", .command, .link),
            ("k", [.command, .shift], .wikiLink),
            ("e", .command, .code),
            ("l", .command, .checklist),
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
