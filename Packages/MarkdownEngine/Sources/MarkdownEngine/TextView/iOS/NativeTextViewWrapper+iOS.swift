#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit

/// SwiftUI bridge for the editor on iOS: the same coordinator, styling and
/// TextKit 2 layout as the Mac's ``NativeTextViewWrapper``, hosted in a
/// `UITextView` (which is its own scroll view).
public struct NativeTextViewWrapper: UIViewRepresentable {
    public typealias Coordinator = NativeTextViewCoordinator

    @Binding public var text: String
    @Binding public var isWikiLinkActive: Bool
    @Binding public var pendingInlineReplacement: InlineReplacementRequest?
    public var configuration: MarkdownEditorConfiguration
    public var fontName: String
    public var fontSize: CGFloat
    public var documentId: String
    public var isEditable: Bool
    public var allowsReadOnlyTaskCheckboxToggling: Bool
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var onLinkClick: ((String) -> Void)?
    public var onCaretRectChange: ((CGRect) -> Void)?
    public var onInlineSelectionChange: ((InlineSelectionState?) -> Void)?
    public var onInlinePreviewKey: ((InlinePreviewKey) -> Bool)?
    public var onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)?
    public var onSpellCheckingPolicyChanged: ((SpellCheckingPolicy) -> Void)?
    public var placeholder: NSAttributedString?
    public var header: AnyView?
    /// The text view, once made (for embedders that drive it: a formatting
    /// bar, scrolling to a line).
    public var onTextView: ((UITextView) -> Void)?
    /// A tap at a character the engine doesn't handle; return true to take it.
    public var onTap: ((UITextView, Int) -> Bool)?
    /// The preview shown on long-press of a `[[wiki link]]`: given the link's
    /// target, the content to show, or nil for no preview.
    public var wikiLinkPreview: ((String) -> UIViewController?)?
    /// The text view scrolled.
    public var onScroll: ((UITextView) -> Void)?
    /// The edit menu for a range (the system's actions are passed in), as
    /// the Mac's `onBuildContextMenu`.
    public var editMenu: ((UITextView, NSRange, [UIMenuElement]) -> UIMenu?)?
    /// Keyboard shortcuts with `#selector(UIResponder…)`-free actions:
    /// each runs `onKeyCommand`.
    public var keyCommands: [UIKeyCommand]
    public var onKeyCommand: ((UITextView, UIKeyCommand) -> Void)?

    public init(
        text: Binding<String>,
        isWikiLinkActive: Binding<Bool> = .constant(false),
        pendingInlineReplacement: Binding<InlineReplacementRequest?> = .constant(nil),
        configuration: MarkdownEditorConfiguration = .default,
        fontName: String = "",
        fontSize: CGFloat = 17,
        documentId: String = "default",
        isEditable: Bool = true,
        allowsReadOnlyTaskCheckboxToggling: Bool = false,
        onPasteImage: ((UIPasteboard) -> String?)? = nil,
        onLinkClick: ((String) -> Void)? = nil,
        onCaretRectChange: ((CGRect) -> Void)? = nil,
        onInlineSelectionChange: ((InlineSelectionState?) -> Void)? = nil,
        onInlinePreviewKey: ((InlinePreviewKey) -> Bool)? = nil,
        onCodeBlockSelectionChange: (([CodeBlockSelection]) -> Void)? = nil,
        onSpellCheckingPolicyChanged: ((SpellCheckingPolicy) -> Void)? = nil,
        placeholder: NSAttributedString? = nil,
        header: AnyView? = nil,
        onTextView: ((UITextView) -> Void)? = nil,
        onTap: ((UITextView, Int) -> Bool)? = nil,
        onScroll: ((UITextView) -> Void)? = nil,
        editMenu: ((UITextView, NSRange, [UIMenuElement]) -> UIMenu?)? = nil,
        keyCommands: [UIKeyCommand] = [],
        onKeyCommand: ((UITextView, UIKeyCommand) -> Void)? = nil,
        wikiLinkPreview: ((String) -> UIViewController?)? = nil
    ) {
        self._text = text
        self._isWikiLinkActive = isWikiLinkActive
        self._pendingInlineReplacement = pendingInlineReplacement
        self.configuration = configuration
        self.fontName = fontName
        self.fontSize = fontSize
        self.documentId = documentId
        self.isEditable = isEditable
        self.allowsReadOnlyTaskCheckboxToggling = allowsReadOnlyTaskCheckboxToggling
        self.onPasteImage = onPasteImage
        self.onLinkClick = onLinkClick
        self.onCaretRectChange = onCaretRectChange
        self.onInlineSelectionChange = onInlineSelectionChange
        self.onInlinePreviewKey = onInlinePreviewKey
        self.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        self.onSpellCheckingPolicyChanged = onSpellCheckingPolicyChanged
        self.placeholder = placeholder
        self.header = header
        self.onTextView = onTextView
        self.onTap = onTap
        self.onScroll = onScroll
        self.editMenu = editMenu
        self.keyCommands = keyCommands
        self.onKeyCommand = onKeyCommand
        self.wikiLinkPreview = wikiLinkPreview
    }

    private func applyHooks(_ textView: NativeTextView, _ coordinator: Coordinator) {
        textView.wikiLinkPreview = wikiLinkPreview
        let linkColor = configuration.theme.link
        if textView.linkTextAttributes[.foregroundColor] as? UIColor != linkColor {
            textView.linkTextAttributes = [.foregroundColor: linkColor,
                                           .underlineStyle: NSUnderlineStyle.single.rawValue]
        }
        textView.onTap = onTap.map { tap in { [weak textView] index in textView.map { tap($0, index) } ?? false } }
        textView.embedderKeyCommands = keyCommands.map { command in
            let copy = UIKeyCommand(title: command.title, image: command.image,
                                    action: #selector(NativeTextView.runEmbedderKeyCommand(_:)),
                                    input: command.input ?? "", modifierFlags: command.modifierFlags,
                                    propertyList: command.propertyList)
            copy.wantsPriorityOverSystemBehavior = command.wantsPriorityOverSystemBehavior
            copy.discoverabilityTitle = command.discoverabilityTitle
            return copy
        }
        textView.onKeyCommand = onKeyCommand.map { run in { [weak textView] command in
            if let textView { run(textView, command) }
        } }
        coordinator.onScroll = onScroll
        coordinator.editMenu = editMenu
    }

    private var font: UIFont {
        UIFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)
    }

    private var insets: UIEdgeInsets {
        UIEdgeInsets(top: configuration.textInsets.vertical, left: configuration.textInsets.horizontal,
                     bottom: configuration.textInsets.vertical, right: configuration.textInsets.horizontal)
    }

    public func makeUIView(context: Context) -> UITextView {
        let textView = NativeTextView()
        guard let textLayoutManager = textView.textLayoutManager else {
            fatalError("UITextView did not create a TextKit 2 stack")
        }
        let coordinator = context.coordinator
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainer.widthTracksTextView = true
        textView.readingWidth = configuration.readingWidth
        textView.baseInsets = insets

        let layoutDelegate = MarkdownLayoutManagerDelegate()
        coordinator.layoutDelegate = layoutDelegate
        textLayoutManager.delegate = layoutDelegate
        textView.configuration = configuration
        coordinator.configuration = configuration
        textView.tintColor = configuration.theme.bodyText
        textView.isEditable = isEditable
        textView.allowsReadOnlyTaskCheckboxToggling = allowsReadOnlyTaskCheckboxToggling
        textView.isSelectable = true
        textView.allowsEditingTextAttributes = false
        // AppKit's default link look (UIKit would paint links in the tint,
        // which here is the caret's body-text colour).
        textView.linkTextAttributes = [.foregroundColor: UIColor.link,
                                       .underlineStyle: NSUnderlineStyle.single.rawValue]
        textView.backgroundColor = .clear
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.font = font
        textView.baseFont = font
        textView.smartDashesType = .no
        textView.isAutomaticSpellingCorrectionEnabled = configuration.spellChecking.automaticSpellingCorrection
        textView.isContinuousSpellCheckingEnabled = configuration.spellChecking.continuousSpellChecking
        textView.onPasteImage = onPasteImage

        let initialState = WikiLinkService.makeDisplayState(from: text) { configuration.services.wikiLinks.name(forID: $0) }
        textView.text = initialState.display
        textView.delegate = coordinator

        let bridge = LayoutBridge(textLayoutManager)
        coordinator.layoutBridge = bridge
        textView.layoutBridge = bridge
        coordinator.textView = textView
        coordinator.wikiLinkMetadata = initialState.metadata
        coordinator.onCaretRectChange = onCaretRectChange
        coordinator.onInlineSelectionChange = onInlineSelectionChange
        coordinator.onInlinePreviewKey = onInlinePreviewKey
        coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        textView.placeholder = placeholder
        textView.setHeader(header)
        applyHooks(textView, coordinator)
        onTextView?(textView)
        return textView
    }

    public func updateUIView(_ uiView: UITextView, context: Context) {
        guard let textView = uiView as? NativeTextView else { return }
        let coordinator = context.coordinator
        let isNodeSwitch = coordinator.documentId != documentId

        textView.allowsReadOnlyTaskCheckboxToggling = allowsReadOnlyTaskCheckboxToggling
        textView.setHeader(header)
        textView.placeholder = placeholder
        textView.onPasteImage = onPasteImage
        applyHooks(textView, coordinator)

        // Raw source mode: as on the Mac, a flip rebuilds and drops undo.
        let rawSourceModeChanged = coordinator.configuration.rawSourceMode != configuration.rawSourceMode
        if rawSourceModeChanged {
            coordinator.configuration.rawSourceMode = configuration.rawSourceMode
            textView.configuration.rawSourceMode = configuration.rawSourceMode
            coordinator.undoManagers[documentId]?.removeAllActions()
            coordinator.didInitialFormatting = false
            DispatchQueue.main.async { coordinator.isWikiLinkActive = false }
        }
        textView.configuration.lists = configuration.lists
        coordinator.configuration.lists = configuration.lists
        textView.configuration.paragraph = configuration.paragraph
        let spacingChanged = coordinator.configuration.paragraph.lineHeightExtraSpacing != configuration.paragraph.lineHeightExtraSpacing
            || coordinator.configuration.paragraph.spacingFactor != configuration.paragraph.spacingFactor
        coordinator.configuration.paragraph = configuration.paragraph
        textView.configuration.readingWidth = configuration.readingWidth
        coordinator.configuration.readingWidth = configuration.readingWidth
        if textView.readingWidth != configuration.readingWidth { textView.readingWidth = configuration.readingWidth }
        if configuration.extensionRegistry.fingerprint != coordinator.configuration.extensionRegistry.fingerprint {
            coordinator.configuration.extensions = configuration.extensions
            textView.configuration.extensions = configuration.extensions
            coordinator.cachedParsedDocument = nil
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            if fullRange.length > 0 { coordinator.restyleParagraphs([fullRange], in: textView) }
        }
        if textView.baseInsets != insets { textView.baseInsets = insets }
        let newImageFingerprint = configuration.services.images.fingerprint()
        let newWikiFingerprint = configuration.services.wikiLinks.fingerprint()
        let imageChanged = newImageFingerprint != coordinator.lastImageFingerprint
        let wikiChanged = newWikiFingerprint != coordinator.lastWikiFingerprint
        if imageChanged || wikiChanged {
            coordinator.lastImageFingerprint = newImageFingerprint
            coordinator.lastWikiFingerprint = newWikiFingerprint
            coordinator.configuration.services = configuration.services
            textView.configuration.services = configuration.services
            if imageChanged, let tlm = textView.textLayoutManager {
                tlm.invalidateLayout(for: tlm.documentRange)
            }
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            if fullRange.length > 0 { coordinator.restyleParagraphs([fullRange], in: textView) }
        }
        if textView.isEditable != isEditable {
            textView.resignFirstResponder()
            textView.isEditable = isEditable
            // Let the embedder update editing-only accessories without
            // replacing the editor, its selection, or its undo history.
            onTextView?(textView)
            textView.reloadInputViews()
        }
        textView.tintColor = coordinator.resolvedCaretColor ?? coordinator.configuration.theme.bodyText

        let fontChanged = coordinator.fontName != fontName || coordinator.fontSize != fontSize
        if let pendingInlineReplacement {
            if pendingInlineReplacement.documentId == documentId,
               coordinator.lastAppliedInlineReplacementID != pendingInlineReplacement.id {
                coordinator.applyInlineReplacement(pendingInlineReplacement, to: textView)
            }
            DispatchQueue.main.async {
                if self.pendingInlineReplacement?.id == pendingInlineReplacement.id {
                    self.pendingInlineReplacement = nil
                }
            }
            return
        }
        // Nothing new from outside: leave the text (and a composition in
        // progress) alone.
        if coordinator.didInitialFormatting && coordinator.lastSyncedText == text && !fontChanged && !spacingChanged {
            return
        }
        if textView.hasMarkedText() && !isNodeSwitch && !fontChanged && !spacingChanged { return }
        if fontChanged || spacingChanged { coordinator.didInitialFormatting = false }
        if isNodeSwitch {
            if let outgoing = coordinator.documentId {
                coordinator.undoContentSnapshots[outgoing] = coordinator.lastSyncedText
            }
            coordinator.documentId = documentId
            coordinator.invalidateUndoIfContentDiverged(for: documentId, incomingText: text)
            coordinator.didInitialFormatting = false
            coordinator.didEnsureLayoutForCurrentDocument = false
            coordinator.resetImageEmbedState()
            textView.setContentOffset(CGPoint(x: 0, y: -textView.adjustedContentInset.top), animated: false)
        }

        let font = self.font
        textView.font = font
        textView.baseFont = font
        coordinator.fontName = fontName
        coordinator.fontSize = fontSize
        // A new editor's first pass runs before it has a size: laying the
        // whole document out at zero width (a character per line) was thrown
        // away as soon as UIKit sized the view.
        coordinator.rebuildTextStorageAndStyle(textView, from: text,
                                               invalidateLayout: isNodeSwitch || rawSourceModeChanged,
                                               layOutDocument: textView.bounds.width > 0)
        textView.refreshPlaceholderVisibility()
        DispatchQueue.main.async {
            coordinator.updateCodeBlockSelection(textView: textView)
        }
        coordinator.onCaretRectChange = onCaretRectChange
        coordinator.onInlineSelectionChange = onInlineSelectionChange
        coordinator.onInlinePreviewKey = onInlinePreviewKey
        coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        coordinator.didInitialFormatting = true
    }

    public func makeCoordinator() -> Coordinator {
        let coordinator = NativeTextViewCoordinator(
            text: $text,
            fontName: fontName,
            fontSize: fontSize,
            isWikiLinkActive: $isWikiLinkActive,
            onLinkClick: onLinkClick,
            onInlineSelectionChange: onInlineSelectionChange
        )
        coordinator.documentId = documentId
        coordinator.configuration = configuration
        coordinator.lastImageFingerprint = configuration.services.images.fingerprint()
        coordinator.lastWikiFingerprint = configuration.services.wikiLinks.fingerprint()
        coordinator.onCodeBlockSelectionChange = onCodeBlockSelectionChange
        coordinator.onInlinePreviewKey = onInlinePreviewKey
        coordinator.userPrefersContinuousSpellChecking = configuration.spellChecking.continuousSpellChecking
        coordinator.userPrefersGrammarChecking = configuration.spellChecking.grammarChecking
        coordinator.userPrefersAutomaticSpellingCorrection = configuration.spellChecking.automaticSpellingCorrection
        coordinator.onSpellCheckingPolicyChanged = onSpellCheckingPolicyChanged
        return coordinator
    }

    public static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        // Commit a composition in progress so the syllable isn't lost.
        if uiView.markedTextRange != nil { uiView.unmarkText() }
    }
}

// MARK: - UIKit delegate → the shared (AppKit-shaped) coordinator

extension NativeTextViewCoordinator {
    public func textViewDidChange(_ textView: UITextView) {
        textDidChange(Notification(name: UITextView.textDidChangeNotification, object: textView))
        resetTypingAttributes(textView)
    }

    public func textViewDidChangeSelection(_ textView: UITextView) {
        textViewDidChangeSelection(Notification(name: Notification.Name("UITextViewDidChangeSelection"), object: textView))
        resetTypingAttributes(textView)
        // After UIKit's own caret scrolling, add breathing room around the caret.
        DispatchQueue.main.async { [weak textView] in textView?.keepCaretComfortablyVisible() }
    }

    public func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        self.textView(textView, shouldChangeTextIn: range, replacementString: text)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let textView = scrollView as? UITextView else { return }
        (textView as? NativeTextView)?.ensureVisibleLayout()
        refreshActiveLinkCaretRect()
        updateCodeBlockSelection(textView: textView)
        onScroll?(textView)
    }

    public func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                         suggestedActions: [UIMenuElement]) -> UIMenu? {
        editMenu?(textView, range, suggestedActions)
    }

    public func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem,
                         defaultAction: UIAction) -> UIAction? {
        // Links are handled on tap by the text view (see NativeTextView).
        nil
    }

    /// AppKit asks the delegate for typing attributes on every change
    /// (`shouldChangeTypingAttributes`); UIKit doesn't, so set them here:
    /// body text, never a heading's style bleeding into the next line.
    func resetTypingAttributes(_ textView: UITextView) {
        guard textView.markedTextRange == nil else { return }
        let attributes = self.textView(textView, shouldChangeTypingAttributes: [:], toAttributes: textView.typingAttributes)
        textView.typingAttributes = attributes
    }
}
#endif
