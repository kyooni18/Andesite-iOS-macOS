#if os(iOS)
import UIKit

/// Markdown controls above the software keyboard: a scrolling row of
/// formatting buttons, then undo, redo and hide-keyboard. Buttons don't
/// take focus, so the caret and any composition stay where they are.
final class MarkdownKeyboardBar: UIInputView {
    private weak var textView: UITextView?
    private var undoButton: UIButton?
    private var redoButton: UIButton?

    private static let items: [(MarkdownFormat, String?, String, String)] = [
        // format, SF Symbol (nil: text label), text label, accessibility label
        (.bold, "bold", "", "Bold"),
        (.italic, "italic", "", "Italic"),
        (.heading, "number", "", "Heading"),
        (.wikiLink, nil, "[[ ]]", "Wiki Link"),
        (.link, "link", "", "Link"),
        (.bulletList, "list.bullet", "", "Bulleted List"),
        (.checklist, "checklist", "", "Checklist"),
        (.numberedList, "list.number", "", "Numbered List"),
        (.code, "chevron.left.forwardslash.chevron.right", "", "Code"),
        (.tag, "tag", "", "Tag"),
        (.quote, "text.quote", "", "Quote"),
        (.table, "tablecells", "", "Table"),
        (.strikethrough, "strikethrough", "", "Strikethrough"),
        (.highlight, "highlighter", "", "Highlight"),
        (.outdent, "decrease.indent", "", "Outdent"),
        (.indent, "increase.indent", "", "Indent"),
    ]

    init(textView: UITextView) {
        self.textView = textView
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 44) }

    private func build() {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        for (format, symbol, title, _) in Self.items {
            let button = makeButton(symbol: symbol, title: title, label: format.title) { [weak self] in
                guard let textView = self?.textView else { return }
                EditorFormatting.apply(format, to: textView)
                self?.updateHistory()
            }
            row.addArrangedSubview(button)
        }
        scroll.addSubview(row)

        let undo = makeButton(symbol: "arrow.uturn.backward", title: "", label: String(localized: "Undo", bundle: .module)) { [weak self] in
            self?.textView?.undoManager?.undo()
            self?.updateHistory()
        }
        let redo = makeButton(symbol: "arrow.uturn.forward", title: "", label: String(localized: "Redo", bundle: .module)) { [weak self] in
            self?.textView?.undoManager?.redo()
            self?.updateHistory()
        }
        let hide = makeButton(symbol: "keyboard.chevron.compact.down", title: "", label: String(localized: "Hide Keyboard", bundle: .module)) { [weak self] in
            _ = self?.textView?.resignFirstResponder()
        }
        undoButton = undo
        redoButton = redo
        let trailing = UIStackView(arrangedSubviews: [separator(), undo, redo, hide])
        trailing.axis = .horizontal
        trailing.spacing = 2
        trailing.translatesAutoresizingMaskIntoConstraints = false

        addSubview(scroll)
        addSubview(trailing)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailing.leadingAnchor),
            trailing.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -4),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(historyChanged), name: .NSUndoManagerCheckpoint, object: nil)
        updateHistory()
    }

    @objc private func historyChanged(_ note: Notification) {
        guard note.object as AnyObject? === textView?.undoManager else { return }
        updateHistory()
    }

    private func updateHistory() {
        undoButton?.isEnabled = textView?.undoManager?.canUndo ?? false
        redoButton?.isEnabled = textView?.undoManager?.canRedo ?? false
    }

    private func makeButton(symbol: String?, title: String, label: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        if let symbol {
            configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .body))
        } else {
            var attributed = AttributedString(title)
            attributed.font = .monospacedSystemFont(ofSize: 15, weight: .semibold)
            configuration.attributedTitle = attributed
        }
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label
        button.largeContentTitle = label
        button.showsLargeContentViewer = true
        button.addInteraction(UILargeContentViewerInteraction())
        button.pointerStyleProvider = { button, _, _ in
            UIPointerStyle(effect: .highlight(UITargetedPreview(view: button)))
        }
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        return button
    }

    private func separator() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([line.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                                     line.heightAnchor.constraint(equalToConstant: 24)])
        return line
    }
}
#endif
