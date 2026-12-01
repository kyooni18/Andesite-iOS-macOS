#if os(iOS)
import UIKit

/// Markdown controls above the software keyboard, in two layers.
///
/// Undo and redo sit on their own short row at the top left, over the
/// note. Below them, the main row scrolls: popup buttons (text style, headings, insert,
/// table) and individual buttons (lists, quote, indentation), with
/// hide-keyboard at the right. A popup button opens a secondary row of its
/// actions above the main row, titled with the popup's name and closed by
/// an ✕; its most recently used actions are pinned at its left. Tapping the
/// popup button again, or another popup button, toggles it. Holding it
/// opens it too. What is on the bar is set in Settings
/// (`KeyboardToolbarLayout`).
///
/// There is no bar background. The note scrolls on under the bar, and a
/// progressive blur, full strength behind the button rows and fading out
/// just above undo and redo, plus a soft halo behind the glyphs, keep it
/// legible. Buttons are plain glyphs that dip when pressed; open state shows
/// as a chevron that turns over. The second row springs open, and its
/// options rise into place. Buttons don't take focus, so the caret and any
/// composition stay put.
///
/// On iPad the bar is one row, centred and no wider than a reading column:
/// undo and redo lead the main row (there is room, and nothing should float
/// over the note on a large screen). With a hardware keyboard the system
/// docks the bar at the bottom of the screen, where its row keeps clear of
/// the home indicator.
final class MarkdownKeyboardBar: UIInputView {
    private weak var textView: UITextView?
    private var layout = KeyboardToolbarStore.load()
    private var openGroup: ToolbarGroup?
    private var undoButton: UIButton?
    private var redoButton: UIButton?
    private var groupButtons: [ToolbarGroup: UIButton] = [:]
    private var chevrons: [ToolbarGroup: UIImageView] = [:]
    private let blur = ProgressiveBlurView(edge: .bottom, maxRadius: 10)
    private let historyRow = UIStackView()
    /// The second row's title, options and ✕, moved and faded as one.
    private let popupContent = UIView()

    private let mainContainer = UIView()
    private let popupContainer = UIView()
    private let popupTitle = UILabel()
    private let popupScroll = ToolbarScrollView()
    private let mainScroll = ToolbarScrollView()
    private let mainFade = CAGradientLayer()
    private let popupFade = CAGradientLayer()
    private let popupRow = UIStackView()
    private let mainRow = UIStackView()
    /// Lifts the undo row over the second row while that is open.
    private var historyLift: NSLayoutConstraint!
    /// Where the rows sit: the safe area, centred and capped at
    /// `maxContentWidth` on wide screens.
    private let content = UILayoutGuide()
    /// One row (iPad) rather than undo and redo on their own row above.
    private let isWide: Bool

    /// The undo/redo row over the note; none on iPad.
    private var historyHeight: CGFloat { isWide ? 0 : Self.compactHistoryHeight }
    private static let compactHistoryHeight: CGFloat = 34
    private static let maxContentWidth: CGFloat = 820
    private static let mainHeight: CGFloat = 42
    private static let popupRowHeight: CGFloat = 40
    /// How far the blur reaches past the bar, above and below, so it has no
    /// edge at its top or where the keyboard starts.
    private static let blurOverhang: CGFloat = 14
    /// Width of the fade on the trailing edge of each scrolling row.
    private static let trailingFadeLength: CGFloat = 20

    init(textView: UITextView) {
        self.textView = textView
        let isWide = UIDevice.current.userInterfaceIdiom == .pad
        self.isWide = isWide
        super.init(frame: CGRect(x: 0, y: 0, width: 320,
                                 height: (isWide ? 0 : Self.compactHistoryHeight) + Self.popupRowHeight + Self.mainHeight),
                   inputViewStyle: .default)
        allowsSelfSizing = true
        backgroundColor = .clear
        clipsToBounds = false
        build()
        reloadMainRow()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        // Always room for the second row, so the bar never changes height
        // and the main row never moves: the keyboard would shift it.
        CGSize(width: UIView.noIntrinsicMetric,
               height: historyHeight + Self.popupRowHeight + Self.mainHeight + (isWide ? safeAreaInsets.bottom : 0))
    }

    /// Docked at the bottom of the screen (a hardware keyboard), the bar
    /// grows by the home indicator's inset so its row stays clear of it.
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        if isWide { invalidateIntrinsicContentSize() }
    }

    /// Above the main row, beside undo and redo and in the second row's slot
    /// while it is closed, the note shows through, so a tap there reaches the
    /// note instead of the bar.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard point.y < mainContainer.frame.minY else { return hit }
        let empty = hit === self || hit === historyRow || (openGroup == nil && hit === popupContainer)
        return empty ? nil : hit
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The keyboard went away: next time it starts with the popup closed.
        if window == nil, openGroup != nil { setPopup(nil, animated: false) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateFade(mainScroll, mainFade)
        updateFade(popupScroll, popupFade)
    }

    /// The trailing fade shows only while more of the row lies past the
    /// edge, so the last buttons, scrolled to (or fitting), are never covered.
    /// It follows the row's bounds, which move as it scrolls. Not animated.
    private func updateFade(_ scroll: UIScrollView, _ fade: CAGradientLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = scroll.bounds
        let width = max(scroll.bounds.width, 1)
        let hidden = scroll.contentSize.width - scroll.contentOffset.x - width
        // Fades in over the last stretch before the end, rather than snapping.
        let strength = min(1, max(0, hidden / Self.trailingFadeLength))
        let start = max(0, 1 - Self.trailingFadeLength / width)
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor,
                       UIColor.black.withAlphaComponent(1 - strength).cgColor]
        fade.locations = [0, NSNumber(value: Double(start)), 1]
        CATransaction.commit()
    }

    /// Configures a scrolling row so its trailing edge fades out. A button cut
    /// by the edge then reads as scrollable, and the inset lets the last
    /// button come to rest clear of the fade.
    private func setUpRow(_ scroll: UIScrollView, fade: CAGradientLayer) {
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInset.right = Self.trailingFadeLength + 4
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        scroll.layer.mask = fade
        scroll.delegate = self
    }

    // MARK: Building

    private func build() {
        // The fade covers the undo row, the overhang and a little more, so it
        // eases in over a longer stretch rather than inside one row.
        blur.fadeLength = historyHeight + Self.blurOverhang + 20
        historyRow.axis = .horizontal
        historyRow.spacing = 0
        for view in [blur, historyRow, popupContainer, mainContainer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        addLayoutGuide(content)
        let fillsWidth = content.widthAnchor.constraint(equalTo: safeAreaLayoutGuide.widthAnchor)
        fillsWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.widthAnchor),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maxContentWidth),
            fillsWidth,
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: isWide ? safeAreaLayoutGuide.bottomAnchor : bottomAnchor),
        ])
        popupContainer.clipsToBounds = true
        popupContent.translatesAutoresizingMaskIntoConstraints = false
        popupContainer.addSubview(popupContent)
        historyLift = historyRow.bottomAnchor.constraint(equalTo: popupContainer.topAnchor, constant: Self.popupRowHeight)

        setUpRow(popupScroll, fade: popupFade)
        popupScroll.translatesAutoresizingMaskIntoConstraints = false
        popupRow.axis = .horizontal
        popupRow.spacing = 2
        popupRow.translatesAutoresizingMaskIntoConstraints = false
        popupScroll.addSubview(popupRow)
        popupContent.addSubview(popupScroll)
        popupTitle.font = .preferredFont(forTextStyle: .caption1)
        popupTitle.adjustsFontForContentSizeCategory = true
        popupTitle.textColor = .secondaryLabel
        popupTitle.translatesAutoresizingMaskIntoConstraints = false
        popupTitle.setContentHuggingPriority(.required, for: .horizontal)
        popupContent.addSubview(popupTitle)
        let close = makeButton(symbol: "xmark", title: "", label: String(localized: "Close Options", bundle: .module)) { [weak self] in
            self?.setPopup(nil, animated: true)
        }
        close.translatesAutoresizingMaskIntoConstraints = false
        popupContent.addSubview(close)

        let scroll = mainScroll
        setUpRow(scroll, fade: mainFade)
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
        let trailing = UIStackView(arrangedSubviews: [separator(), hide])
        trailing.axis = .horizontal
        trailing.spacing = 2
        trailing.translatesAutoresizingMaskIntoConstraints = false
        // Undo and redo: their own row over the note, or (iPad) fixed at the
        // start of the main row.
        let leading = UIStackView(arrangedSubviews: isWide ? [undo, redo, separator()] : [])
        leading.axis = .horizontal
        leading.spacing = 2
        leading.translatesAutoresizingMaskIntoConstraints = false
        if !isWide {
            historyRow.addArrangedSubview(undo)
            historyRow.addArrangedSubview(redo)
            // Empty, the stack has no width of its own: left free, layout may
            // widen the scroll row to its content, which then can't scroll and
            // runs under the trailing fade.
            leading.widthAnchor.constraint(equalToConstant: 0).isActive = true
        }
        historyRow.isHidden = isWide

        mainContainer.addSubview(leading)
        mainContainer.addSubview(scroll)
        mainContainer.addSubview(trailing)
        NSLayoutConstraint.activate([
            // Follows the undo row, so the blur grows only with the second row.
            blur.topAnchor.constraint(equalTo: historyRow.topAnchor, constant: -Self.blurOverhang),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor, constant: Self.blurOverhang),
            popupContent.leadingAnchor.constraint(equalTo: popupContainer.leadingAnchor),
            popupContent.trailingAnchor.constraint(equalTo: popupContainer.trailingAnchor),
            popupContent.topAnchor.constraint(equalTo: popupContainer.topAnchor),
            popupContent.heightAnchor.constraint(equalToConstant: Self.popupRowHeight),
            historyLift,
            historyRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            historyRow.heightAnchor.constraint(equalToConstant: historyHeight),
            // Required, and fixed: the keyboard sizes the bar from this chain.
            popupContainer.topAnchor.constraint(equalTo: topAnchor, constant: historyHeight),
            popupContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            popupContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            popupContainer.heightAnchor.constraint(equalToConstant: Self.popupRowHeight),
            mainContainer.topAnchor.constraint(equalTo: popupContainer.bottomAnchor),
            mainContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainContainer.heightAnchor.constraint(equalToConstant: Self.mainHeight),
            mainContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            popupTitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            popupTitle.centerYAnchor.constraint(equalTo: popupScroll.centerYAnchor),
            popupScroll.leadingAnchor.constraint(equalTo: popupTitle.trailingAnchor, constant: 8),
            popupScroll.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -4),
            popupScroll.topAnchor.constraint(equalTo: popupContent.topAnchor),
            popupScroll.heightAnchor.constraint(equalToConstant: Self.popupRowHeight),
            close.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -4),
            close.centerYAnchor.constraint(equalTo: popupScroll.centerYAnchor),
            popupRow.leadingAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.leadingAnchor),
            popupRow.trailingAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.trailingAnchor),
            popupRow.topAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.topAnchor),
            popupRow.bottomAnchor.constraint(equalTo: popupScroll.contentLayoutGuide.bottomAnchor),
            popupRow.heightAnchor.constraint(equalTo: popupScroll.frameLayoutGuide.heightAnchor),

            leading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            leading.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            leading.heightAnchor.constraint(equalTo: mainContainer.heightAnchor),
            scroll.leadingAnchor.constraint(equalTo: leading.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: mainContainer.bottomAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailing.leadingAnchor),
            trailing.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -4),
            trailing.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            // Same height as the scrolling row, so all targets line up.
            trailing.heightAnchor.constraint(equalTo: mainContainer.heightAnchor),
            mainRow.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            mainRow.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            mainRow.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            mainRow.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            mainRow.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(historyChanged), name: .NSUndoManagerCheckpoint, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(layoutChanged), name: KeyboardToolbarStore.didChange, object: nil)
        updateHistory()
        // A glow in the page's colour behind the glyphs, over the blurred text.
        for view in [historyRow, mainContainer, popupContent] { applyHalo(to: view) }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            for view in [self.historyRow, self.mainContainer, self.popupContent] { self.applyHalo(to: view) }
        }
        popupContent.alpha = 0
        popupContent.isUserInteractionEnabled = false
    }

    private func applyHalo(to view: UIView) {
        view.layer.shadowColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        view.layer.shadowOpacity = 0.9
        view.layer.shadowRadius = 5
        view.layer.shadowOffset = .zero
    }

    /// The main row: the entries, in the order set in Settings.
    private func reloadMainRow() {
        mainRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        groupButtons = [:]
        chevrons = [:]
        for entry in layout.entries {
            switch entry {
            case .group(let group): mainRow.addArrangedSubview(groupButton(group))
            case .action(let action): mainRow.addArrangedSubview(actionButton(action))
            }
        }
        updateGroupSelection()
    }

    /// The popup's row: its recent actions, a divider, then all its actions.
    private func reloadPopupRow(_ group: ToolbarGroup, keepsOffset: Bool = false) {
        popupTitle.text = group.title
        popupRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let recent = layout.shortcuts(in: group)
        for action in recent {
            popupRow.addArrangedSubview(actionButton(action))
        }
        if !recent.isEmpty { popupRow.addArrangedSubview(separator()) }
        for action in layout.actions(in: group) {
            popupRow.addArrangedSubview(actionButton(action))
        }
        if !keepsOffset { popupScroll.setContentOffset(.zero, animated: false) }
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
        UIImage(systemName: "chevron.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .heavy))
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
            // Turns over (rather than swapping images), so it can animate.
            chevrons[group]?.transform = open ? CGAffineTransform(rotationAngle: .pi * 0.999) : .identity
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
            if !layout.popupStaysOpen {
                setPopup(nil, animated: true)
            } else if let group = openGroup {
                // The pinned recents change under the finger: fade them over.
                UIView.transition(with: popupRow, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.reloadPopupRow(group, keepsOffset: true)
                }
            }
        }
    }

    /// Opens `group`'s secondary row (or closes it for nil), above the main
    /// row: the options rise and fade in; closing reverses it; switching rows
    /// while open cross-fades the options in place.
    private func setPopup(_ group: ToolbarGroup?, animated: Bool) {
        let wasOpen = openGroup != nil
        let isOpen = group != nil
        openGroup = group
        let animate = animated && !UIAccessibility.isReduceMotionEnabled
        let selection = { self.updateGroupSelection() }
        if animate {
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: selection)
        } else {
            selection()
        }

        if wasOpen && isOpen, let group {
            if animate {
                UIView.transition(with: popupContent, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.reloadPopupRow(group)
                }
            } else {
                reloadPopupRow(group)
            }
            return
        }
        guard wasOpen != isOpen else { return }
        if let group {
            reloadPopupRow(group)
            popupContent.alpha = 0
            popupContent.transform = CGAffineTransform(translationX: 0, y: 10).scaledBy(x: 0.97, y: 0.97)
        }
        popupContent.isUserInteractionEnabled = isOpen
        // The bar keeps its height and the main row stays put: the second row
        // fades in over it, and the undo row (with the blur) rises above it.
        let changes = { [self] in
            historyLift.constant = isOpen ? 0 : Self.popupRowHeight
            popupContent.alpha = isOpen ? 1 : 0
            popupContent.transform = isOpen ? .identity : CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.97, y: 0.97)
            layoutIfNeeded()
        }
        if animate {
            UIView.animate(withDuration: isOpen ? 0.42 : 0.25, delay: 0, usingSpringWithDamping: isOpen ? 0.78 : 1,
                           initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState],
                           animations: changes)
        } else {
            changes()
        }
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
        // Dips under the finger and springs back.
        button.addAction(UIAction { [weak button] _ in Self.press(button, down: true) }, for: [.touchDown, .touchDragEnter])
        button.addAction(UIAction { [weak button] _ in Self.press(button, down: false) },
                         for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        return button
    }

    private static func press(_ button: UIButton?, down: Bool) {
        guard let button, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: down ? 0.12 : 0.35, delay: 0, usingSpringWithDamping: down ? 1 : 0.55,
                       initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            button.transform = down ? CGAffineTransform(scaleX: 0.86, y: 0.86) : .identity
        }
    }

    /// A short hairline, centred in a slot that a filling stack view may
    /// stretch to the row's height without stretching the line.
    private func separator() -> UIView {
        let slot = UIView()
        slot.isUserInteractionEnabled = false
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        slot.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(line)
        let height = slot.heightAnchor.constraint(equalToConstant: 24)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([line.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
                                     line.heightAnchor.constraint(equalToConstant: 24),
                                     line.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
                                     line.leadingAnchor.constraint(equalTo: slot.leadingAnchor, constant: 2),
                                     line.trailingAnchor.constraint(equalTo: slot.trailingAnchor, constant: -2),
                                     slot.heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
                                     height])
        return slot
    }
}

extension MarkdownKeyboardBar: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === mainScroll { updateFade(mainScroll, mainFade) }
        else if scrollView === popupScroll { updateFade(popupScroll, popupFade) }
    }
}

/// A row of buttons that scrolls however a drag starts: a plain scroll view
/// leaves a touch that lands on a button to the button, and every point of
/// the row is a button.
private final class ToolbarScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIControl ? true : super.touchesShouldCancel(in: view)
    }
}
#endif
