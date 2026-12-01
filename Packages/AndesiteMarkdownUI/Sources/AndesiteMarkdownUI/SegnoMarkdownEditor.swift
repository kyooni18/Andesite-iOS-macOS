import SwiftUI
import MarkdownEngine
import MarkdownEngineCodeBlocks
import MarkdownEngineLatex
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// A SwiftUI Markdown field backed by the same native editor used by Segno on macOS.
///
/// Use it like a multiline TextField:
///     SegnoMarkdownEditor("Write Markdown…", text: $markdown)
///
/// The bound String always contains Markdown source, not rendered text.
/// On platforms where Segno's AppKit editor is unavailable, a plain TextEditor is used.
public struct SegnoMarkdownEditor: View {
    @Binding private var text: String

    private let prompt: String
    private let fontName: String
    private let fontSize: CGFloat
    private let codeFontName: String
    private let rawSourceMode: Bool
    private let isEditable: Bool
    private let allowsReadOnlyTaskCheckboxToggling: Bool
    private let onOpenWikiLink: ((String) -> Void)?
    private let onOpenTag: ((String) -> Void)?
    private let navigator: MarkdownEditorNavigator?
    /// Shown above the text and scrolled with it (a note's title, say).
    private let header: AnyView?

    @Environment(\.isEnabled) private var isEnabled

    // Stable per editor, rather than per text value; avoids resetting the selection,
    // the undo history and the scroll position on every keystroke.
    private let imageProvider: AndesiteEmbeddedImageProvider?
    @State private var documentID = UUID().uuidString
    @State private var conversion = SyntaxConversionCache()
    #if os(macOS)
    @State private var editorAccess = MarkdownEditorAccess()
    @StateObject private var codeBlockModel = CodeBlockPresentationModel()
    #elseif os(iOS)
    @State private var tagPills = TagPillControllerIOS()
    #endif
    @Environment(\.markdownAccentColor) private var accentColor
    private let wikiLinkPreview: ((String) -> WikiLinkPreview?)?

    public init(
        _ prompt: String = "",
        text: Binding<String>,
        isEditable: Bool = true,
        allowsReadOnlyTaskCheckboxToggling: Bool = false,
        fontName: String = "SF Pro",
        fontSize: CGFloat = 16,
        codeFontName: String = "SF Mono",
        rawSourceMode: Bool = false,
        onOpenWikiLink: ((String) -> Void)? = nil,
        onOpenTag: ((String) -> Void)? = nil,
        navigator: MarkdownEditorNavigator? = nil,
        header: AnyView? = nil,
        imageURLForEmbed: (@Sendable (String) -> URL?)? = nil,
        imageFingerprint: AnyHashable = 0,
        wikiLinkPreview: ((String) -> WikiLinkPreview?)? = nil
    ) {
        self.wikiLinkPreview = wikiLinkPreview
        self.onOpenTag = onOpenTag
        self.navigator = navigator
        self.header = header
        self.prompt = prompt
        self._text = text
        self.isEditable = isEditable
        self.allowsReadOnlyTaskCheckboxToggling = allowsReadOnlyTaskCheckboxToggling
        self.fontName = fontName
        self.fontSize = fontSize
        self.codeFontName = codeFontName
        self.rawSourceMode = rawSourceMode
        self.onOpenWikiLink = onOpenWikiLink
        self.imageProvider = imageURLForEmbed.map {
            AndesiteEmbeddedImageProvider(resolveURL: $0, version: imageFingerprint)
        }
    }

    #if os(macOS)
    /// Use the exact installed AppKit font, including its PostScript name and point size.
    public init(
        _ prompt: String = "",
        text: Binding<String>,
        isEditable: Bool = true,
        allowsReadOnlyTaskCheckboxToggling: Bool = false,
        font: NSFont,
        codeFontName: String = "SF Mono",
        rawSourceMode: Bool = false,
        onOpenWikiLink: ((String) -> Void)? = nil,
        onOpenTag: ((String) -> Void)? = nil,
        navigator: MarkdownEditorNavigator? = nil,
        header: AnyView? = nil,
        imageURLForEmbed: (@Sendable (String) -> URL?)? = nil,
        imageFingerprint: AnyHashable = 0,
        wikiLinkPreview: ((String) -> WikiLinkPreview?)? = nil
    ) {
        self.init(
            prompt, text: text, isEditable: isEditable,
            allowsReadOnlyTaskCheckboxToggling: allowsReadOnlyTaskCheckboxToggling,
            fontName: font.fontName, fontSize: font.pointSize,
            codeFontName: codeFontName, rawSourceMode: rawSourceMode,
            onOpenWikiLink: onOpenWikiLink,
            onOpenTag: onOpenTag,
            navigator: navigator,
            header: header,
            imageURLForEmbed: imageURLForEmbed,
            imageFingerprint: imageFingerprint,
            wikiLinkPreview: wikiLinkPreview
        )
    }
    #endif

    public var body: some View {
        #if os(macOS)
        NativeTextViewWrapper(
            text: engineText,
            configuration: editorConfiguration,
            fontName: fontName,
            fontSize: fontSize,
            documentId: documentID,
            isEditable: isEditable && isEnabled,
            onLinkClick: { target in onOpenWikiLink?(target) },
            onBuildContextMenu: { [editorAccess] menu, selection in
                FormatContextMenu.build(menu, selection: selection, textView: editorAccess.textView)
            },
            placeholder: prompt.isEmpty ? nil : NSAttributedString(
                string: prompt,
                attributes: [
                    .foregroundColor: NSColor.placeholderTextColor,
                    .font: NSFont(name: fontName, size: fontSize)
                        ?? .systemFont(ofSize: fontSize)
                ]
            ),
            header: header,
            wikiLinkPreview: wikiLinkPreview.map { _ in { previewController($0) } }
        )
        .overlay(alignment: .topLeading) {
            if !rawSourceMode {
                CodeBlockAccessoryOverlay(model: codeBlockModel) { [editorAccess] range in
                    guard let text = editorAccess.textView?.string as NSString?, NSMaxRange(range) <= text.length else { return nil }
                    return text.substring(with: range)
                }
                    .zIndex(-4)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .background(LinkCursor())
        .background {
            MarkdownEditorAccessBridge(
                access: editorAccess,
                onOpenTag: rawSourceMode ? nil : onOpenTag,
                navigator: navigator,
                onCodeBlocksChange: { blocks in
                    if codeBlockModel.blocks != blocks {
                        codeBlockModel.blocks = blocks
                    }
                },
                onCodeBlockScroll: { offset in
                    if codeBlockModel.scroll.offset != offset {
                        codeBlockModel.scroll.offset = offset
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
        #elseif os(iOS)
        // The same engine as on the Mac, hosted in a UITextView.
        NativeTextViewWrapper(
            text: engineText,
            configuration: editorConfiguration,
            fontName: fontName,
            fontSize: fontSize,
            documentId: documentID,
            isEditable: isEditable && isEnabled,
            allowsReadOnlyTaskCheckboxToggling: allowsReadOnlyTaskCheckboxToggling && isEnabled,
            onLinkClick: { target in onOpenWikiLink?(target) },
            placeholder: prompt.isEmpty ? nil : NSAttributedString(
                string: prompt,
                attributes: [.foregroundColor: UIColor.placeholderText,
                             .font: UIFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)]
            ),
            header: header,
            onTextView: { [tagPills, navigator] textView in
                textView.inputAccessoryView = isEditable ? MarkdownKeyboardBar(textView: textView) : nil
                if UIDevice.current.userInterfaceIdiom == .pad {
                    // The bar carries undo, redo and formatting, so the system's
                    // shortcut groups would only repeat them (and, with a
                    // hardware keyboard, float over the bar).
                    textView.inputAssistantItem.leadingBarButtonGroups = []
                    textView.inputAssistantItem.trailingBarButtonGroups = []
                }
                textView.smartQuotesType = .no
                textView.accessibilityLabel = String(localized: "Note text", bundle: .module)
                tagPills.attach(to: textView)
                navigator?.attach(to: textView)
            },
            onTap: { [tagPills] _, index in
                guard !rawSourceMode, let onOpenTag, let name = tagPills.tag(at: index) else { return false }
                onOpenTag(name)
                return true
            },
            onScroll: { [tagPills, navigator] _ in
                navigator?.scrolled()
                tagPills.scrolled()
            },
            editMenu: { textView, range, suggested in
                FormatEditMenu.menu(for: textView, suggested: suggested)
            },
            keyCommands: FormatEditMenu.keyCommands,
            onKeyCommand: { textView, command in
                guard let raw = command.propertyList as? String, let format = MarkdownFormat(rawValue: raw) else { return }
                EditorFormatting.apply(format, to: textView)
            },
            wikiLinkPreview: wikiLinkPreview.map { _ in { previewController($0) } }
        )
        .background(Color(uiColor: .systemBackground))
        .onChange(of: text) { tagPills.changed() }
        .onChange(of: accentColor, initial: true) { _, color in
            tagPills.color = color.map(UIColor.init) ?? .tintColor
        }
        #else
        TextEditor(text: $text)
            .font(.custom(fontName, size: fontSize))
            .disabled(!isEditable || !isEnabled)
        #endif
    }

    /// The text in the engine's link order. Each keystroke converts once
    /// (engine to Andesite); the update pass that follows reads it back
    /// from the cache instead of converting again.
    private var engineText: Binding<String> {
        Binding(
            get: { rawSourceMode ? text : conversion.forEngine(text) },
            set: { text = rawSourceMode ? $0 : conversion.fromEngine($0) }
        )
    }

    // Mirrors Segno's editor defaults without importing its document/window UI.
    /// Links, wiki links included, follow the accent colour.
    private var linkColor: NSColor {
        #if os(macOS)
        accentColor.map(NSColor.init) ?? .controlAccentColor
        #else
        accentColor.map(UIColor.init) ?? .tintColor
        #endif
    }

    #if os(macOS)
    private func previewController(_ target: String) -> NSViewController? {
        guard let preview = wikiLinkPreview?(target) else { return nil }
        let host = NSHostingController(rootView: WikiLinkPreviewView(preview: preview).environment(\.markdownAccentColor, accentColor))
        host.preferredContentSize = NSSize(width: 380, height: 280)
        return host
    }
    #else
    private func previewController(_ target: String) -> UIViewController? {
        guard let preview = wikiLinkPreview?(target) else { return nil }
        let host = UIHostingController(rootView: WikiLinkPreviewView(preview: preview).environment(\.markdownAccentColor, accentColor))
        host.preferredContentSize = CGSize(width: 340, height: 300)
        return host
    }
    #endif

    private var editorConfiguration: MarkdownEditorConfiguration {
        var configuration = MarkdownEditorConfiguration.default
        configuration.headings.topSpacingEm = [0.30, 0.26, 0.22, 0.18, 0.14, 0.10]
        configuration.textInsets = TextInsets(horizontal: 16, vertical: 16)
        configuration.codeBlock.fontSizeScale = 0.85
        configuration.codeBlock.paragraphSpacing = 2
        configuration.codeBlock.horizontalIndent = 12
        configuration.inlineCode.fontSizeScale = 0.85
        configuration.lists.indentPerLevel = 27.5
        let spacing = EditorPreferences.lineSpacing.extra
        configuration.lists.extraLineHeight = spacing
        configuration.paragraph.spacingFactor = 0.25
        configuration.paragraph.lineHeightExtraSpacing = spacing
        configuration.readingWidth = EditorPreferences.pageWidth.points
        configuration.lists.autoClosePairsEnabled = EditorPreferences.flag(EditorPreferences.autoClosePairsKey, default: true)
        configuration.lists.helpersEnabled = EditorPreferences.flag(EditorPreferences.listShortcutsKey, default: true)
        if !EditorPreferences.flag(EditorPreferences.spellCheckKey, default: true) {
            configuration.spellChecking = SpellCheckingPolicy(continuousSpellChecking: false, grammarChecking: false,
                                                              automaticSpellingCorrection: false)
        }
        configuration.services.syntaxHighlighter = SharedSyntaxHighlighters.highlighter(
            codeFontName: codeFontName
        )
        configuration.services.latex = SwiftMathBridge()
        if let imageProvider {
            configuration.services.images = imageProvider
        }
        configuration.services.wikiLinks = AndesiteWikiLinks()
        configuration.rawSourceMode = rawSourceMode
        configuration.theme.link = linkColor
        configuration.extensions = [HighlightExtension(), StrikethroughExtension(), UnderlineExtension()]
        return configuration
    }

}

/// The last conversion between Andesite's and the engine's link order,
/// both ways (the swap is its own inverse, so one pair serves both).
final class SyntaxConversionCache {
    private var andesite = ""
    private var engine = ""

    func forEngine(_ text: String) -> String {
        if text == andesite { return engine }
        if text == engine { return andesite }
        remember(andesite: text, engine: AndesiteMarkdownSyntax.forEngine(text))
        return engine
    }

    func fromEngine(_ text: String) -> String {
        if text == engine { return andesite }
        remember(andesite: AndesiteMarkdownSyntax.fromEngine(text), engine: text)
        return andesite
    }

    private func remember(andesite: String, engine: String) {
        self.andesite = andesite
        self.engine = engine
    }
}
