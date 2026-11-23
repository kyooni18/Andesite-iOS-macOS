#if os(iOS)
import UIKit

/// Markdown controls above the software keyboard, in two layers.
///
/// The main row scrolls: first the actions used most recently (shortcuts),
/// then popup buttons (text style, headings, insert, table) and individual
/// buttons (lists, quote, indentation), then undo, redo and hide-keyboard.
/// A popup button opens a secondary row of its actions above the main row,
/// titled with the popup's name and closed by an ✕; tapping the popup button
/// again, or another popup button, toggles it. Holding it opens it too.
/// What is on the bar is set in Settings (`KeyboardToolbarLayout`).
///
/// Buttons are plain glyphs with no fill; open state shows as a flipped
/// chevron, not a tint. Buttons don't take focus, so the caret and any
/// composition stay put.
final class MarkdownKeyboardBar: UIInputView {
    private weak var textView: UITextView?
    private var layout = KeyboardToolbarStore.load()
    private var openGroup: ToolbarGroup?
    private var undoButton: UIButton?
    private var redoButton: UIButton?
    private var groupButtons: [ToolbarGroup: UIButton] = [:]
    private var chevrons: [ToolbarGroup: UIImageView] = [:]

    private let mainContainer = UIView()
    private let popupContainer = UIView()
    private let popupTitle = UILabel()
    private let popupScroll = UIScrollView()
    private let popupRow = UIStackView()
    private let mainRow = UIStackView()
    private var popupHeight: NSLayoutConstraint!

    private static let mainHeight: CGFloat = 44
    private static let popupRowHeight: CGFloat = 42

    init(textView: UITextView) {
        self.textView = textView
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.mainHeight), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        build()
        reloadMainRow()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric,
               height: Self.mainHeight + (openGroup == nil ? 0 : Self.popupRowHeight))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The keyboard went away: next time it starts with the popup closed.
        if window == nil, openGroup != nil { setPopup(nil, animated: false) }
    }

    // MARK: Building

    private func build() {
        for view in [popupContainer, mainContainer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        popupContainer.clipsToBounds = true
        popupHeight = popupContainer.heightAnchor.constraint(equalToConstant: 0)

        popupScroll.showsHorizontalScrollIndicator = false
        popupScroll.translatesAutoresizingMaskIntoConstraints = false
        popupRow.axis = .horizontal
        popupRow.spacing = 2
        popupRow.translatesAutoresizingMaskIntoConstraints = false
        popupScroll.addSubview(popupRow)
        popupContainer.addSubview(popupScroll)
        popupTitle.font = .preferredFont(forTextStyle: .caption1)
        popupTitle.adjustsFontForContentSizeCategory = true
        popupTitle.textColor = .secondaryLabel
        popupTitle.translatesAutoresizingMaskIntoConstraints = false
        popupTitle.setContentHuggingPriority(.required, for: .horizontal)
        popupContainer.addSubview(popupTitle)
        let close = makeButton(symbol: "xmark", title: "", label: String(localized: "Close Options", bundle: .module)) { [weak self] in
            self?.setPopup(nil, animated: true)
        }
        close.translatesAutoresizingMaskIntoConstraints = false
        popupContainer.addSubview(close)
        let hairline = UIView()
        hairline.backgroundColor = .separator
        hairline.translatesAutoresizingMaskIntoConstraints = false
        popupContainer.addSubview(hairline)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        mainRow.axis = .horizontal
        mainRow.spacing = 2
        mainRow.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(mainRow)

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
        // Same height as the scrolling row, so all targets line up.
        trailing.heightAnchor.constraint(equalTo: mainContainer.heightAnchor).isActive = true

        mainContainer.addSubview(scroll)
        mainContainer.addSubview(trailing)
        NSLayoutConstraint.activate([
            popupContainer.topAnchor.constraint(equalTo: topAnchor),
            popupContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            popupContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            popupHeight,
            mainContainer.topAnchor.constraint(equalTo: popupContainer.bottomAnchor),
            mainContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainContainer.heightAnchor.constraint(equalToConstant: Self.mainHeight),
            mainContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            popupTitle.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
            popupTitle.centerYAnchor.constraint(equalTo: popupScroll.centerYAnchor),
            popupScroll.leadingAnchor.constraint(equalTo: popupTitle.trailingAnchor, constant: 8),
            popupScroll.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -4),
            popupScroll.topAnchor.constraint(equalTo: popupContainer.topAnchor),
            popupScroll.heightAnchor.constraint(equalToConstant: Self.popupRowHeight),
            close.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -4),
            close.centerYAnchor.constraint(equalTo: popupScroll.centerYAnchor),
            popupRow.leadingAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.leadingAnchor),
            popupRow.trailingAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.trailingAnchor),
            popupRow.topAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.topAnchor),
            popupRow.bottomAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.bottomAnchor),
            popupRow.heightAnchor.constraint(equalTo: popupScroll.frameLayoutGuide.heightAnchor),
            hairline.leadingAnchor.constraint(equalTo: popupContainer.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: popupContainer.trailingAnchor),
            hairline.bottomAnchor.constraint(equalTo: popupContainer.bottomAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),

            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: mainContainer.bottomAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailing.leadingAnchor),
            trailing.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -4),
            trailing.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            mainRow.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            mainRow.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            mainRow.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            mainRow.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            mainRow.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(historyChanged), name: .NSUndoManagerCheckpoint, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(layoutChanged), name: KeyboardToolbarStore.didChange, object: nil)
        updateHistory()
    }

    /// The main row: shortcuts, a divider, then the entries.
    private func reloadMainRow() {
        mainRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        groupButtons = [:]
        let shortcuts = layout.shortcuts
        for action in shortcuts {
            mainRow.addArrangedSubview(actionButton(action))
        }
        if !shortcuts.isEmpty, !layout.entries.isEmpty { mainRow.addArrangedSubview(separator()) }
        for entry in layout.entries {
            switch entry {
            case .group(let group): mainRow.addArrangedSubview(groupButton(group))
            case .action(let action): mainRow.addArrangedSubview(actionButton(action))
            }
        }
        updateGroupSelection()
    }

    private func reloadPopupRow(_ group: ToolbarGroup) {
        popupTitle.text = group.title
        popupRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for action in layout.actions(in: group) {
            popupRow.addArrangedSubview(actionButton(action))
        }
        popupScroll.setContentOffset(.zero, animated: false)
    }

    // MARK: Buttons

    private func actionButton(_ action: ToolbarAction) -> UIButton {
        makeButton(symbol: action.symbol, title: action.label, label: action.title) { [weak self] in
            self?.perform(action)
        }
    }

    private func groupButton(_ group: ToolbarGroup) -> UIButton {
        let button = makeButton(symbol: group.symbol, title: "", label: group.title) { [weak self] in
            guard let self else { return }
            // A tap toggles the popup.
            self.setPopup(self.openGroup == group ? nil : group, animated: true)
        }
        // A hold opens it too.
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(groupHeld(_:)))
        hold.minimumPressDuration = 0.3
        button.addGestureRecognizer(hold)
        button.accessibilityHint = String(localized: "Opens more formatting options", bundle: .module)
        // A small chevron marks it as a popup; it flips while the popup is open.
        let chevron = UIImageView(image: chevronImage(open: false))
        chevron.tintColor = .secondaryLabel
        chevron.isUserInteractionEnabled = false
        chevron.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(chevron)
        NSLayoutConstraint.activate([chevron.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -5),
                                     chevron.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -5)])
        chevrons[group] = chevron
        groupButtons[group] = button
        return button
    }

    private func chevronImage(open: Bool) -> UIImage? {
        UIImage(systemName: open ? "chevron.down" : "chevron.up",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .heavy))
    }

    @objc private func groupHeld(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let group = groupButtons.first(where: { $0.value === gesture.view })?.key else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if openGroup != group { setPopup(group, animated: true) }
    }

    private func updateGroupSelection() {
        for (group, button) in groupButtons {
            let open = group == openGroup
            button.isSelected = open
            chevrons[group]?.image = chevronImage(open: open)
            button.accessibilityValue = open ? String(localized: "Open", bundle: .module) : nil
        }
    }

    // MARK: Behavior

    private func perform(_ action: ToolbarAction) {
        guard let textView else { return }
        EditorFormatting.apply(action, to: textView)
        updateHistory()
        if action.group != nil {
            layout.recordUse(action)
            KeyboardToolbarStore.save(layout, notify: false)
            reloadMainRow()
            if !layout.popupStaysOpen { setPopup(nil, animated: true) }
        }
    }

    /// Opens `group`'s secondary row (or closes it for nil).
    private func setPopup(_ group: ToolbarGroup?, animated: Bool) {
        let wasOpen = openGroup != nil
        openGroup = group
        if let group { reloadPopupRow(group) }
        updateGroupSelection()
        guard wasOpen != (group != nil) else { return }
        popupHeight.constant = group == nil ? 0 : Self.popupRowHeight
        invalidateIntrinsicContentSize()
        let relayout = { [self] in
            superview?.layoutIfNeeded()
            layoutIfNeeded()
        }
        if animated { UIView.animate(withDuration: 0.2, animations: relayout) } else { relayout() }
    }

    @objc private func layoutChanged() {
        layout = KeyboardToolbarStore.load()
        if let group = openGroup, !layout.entries.contains(.group(group)) {
            setPopup(nil, animated: false)
        } else if let group = openGroup {
            reloadPopupRow(group)
        }
        reloadMainRow()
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
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        // Plain: no fill in any state. Disabled (nothing to undo) only dims.
        button.configurationUpdateHandler = { button in
            var updated = button.configuration
            updated?.baseForegroundColor = button.isEnabled ? .label : .tertiaryLabel
            button.configuration = updated
        }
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
