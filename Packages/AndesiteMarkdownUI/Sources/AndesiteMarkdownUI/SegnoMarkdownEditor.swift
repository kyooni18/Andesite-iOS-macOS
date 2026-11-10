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
    @StateObject private var styleCache = MarkdownStyleServiceCache()
    #if os(macOS)
    @State private var editorAccess = MarkdownEditorAccess()
    @StateObject private var codeBlockModel = CodeBlockPresentationModel()
    #elseif os(iOS)
    @State private var tagPills = TagPillControllerIOS()
    @Environment(\.markdownAccentColor) private var accentColor
    #endif

    public init(
        _ prompt: String = "",
        text: Binding<String>,
        isEditable: Bool = true,
        fontName: String = "SF Pro",
        fontSize: CGFloat = 16,
        codeFontName: String = "SF Mono",
        rawSourceMode: Bool = false,
        onOpenWikiLink: ((String) -> Void)? = nil,
        onOpenTag: ((String) -> Void)? = nil,
        navigator: MarkdownEditorNavigator? = nil,
        header: AnyView? = nil,
        imageURLForEmbed: (@Sendable (String) -> URL?)? = nil,
        imageFingerprint: AnyHashable = 0
    ) {
        self.onOpenTag = onOpenTag
        self.navigator = navigator
        self.header = header
        self.prompt = prompt
        self._text = text
        self.isEditable = isEditable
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
        font: NSFont,
        codeFontName: String = "SF Mono",
        rawSourceMode: Bool = false,
        onOpenWikiLink: ((String) -> Void)? = nil,
        onOpenTag: ((String) -> Void)? = nil,
        navigator: MarkdownEditorNavigator? = nil,
        header: AnyView? = nil,
        imageURLForEmbed: (@Sendable (String) -> URL?)? = nil,
        imageFingerprint: AnyHashable = 0
    ) {
        self.init(
            prompt, text: text, isEditable: isEditable,
            fontName: font.fontName, fontSize: font.pointSize,
            codeFontName: codeFontName, rawSourceMode: rawSourceMode,
            onOpenWikiLink: onOpenWikiLink,
            onOpenTag: onOpenTag,
            navigator: navigator,
            header: header,
            imageURLForEmbed: imageURLForEmbed,
            imageFingerprint: imageFingerprint
        )
    }
    #endif

    public var body: some View {
        #if os(macOS)
        NativeTextViewWrapper(
            text: Binding(
                get: { rawSourceMode ? text : AndesiteMarkdownSyntax.forEngine(text) },
                set: { text = rawSourceMode ? $0 : AndesiteMarkdownSyntax.fromEngine($0) }
            ),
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
            header: header
        )
        .overlay(alignment: .topLeading) {
            if !rawSourceMode {
                CodeBlockAccessoryOverlay(model: codeBlockModel)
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
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
        #elseif os(iOS)
        // The same engine as on the Mac, hosted in a UITextView.
        NativeTextViewWrapper(
            text: Binding(
                get: { rawSourceMode ? text : AndesiteMarkdownSyntax.forEngine(text) },
                set: { text = rawSourceMode ? $0 : AndesiteMarkdownSyntax.fromEngine($0) }
            ),
            configuration: editorConfiguration,
            fontName: fontName,
            fontSize: fontSize,
            documentId: documentID,
            isEditable: isEditable && isEnabled,
            onLinkClick: { target in onOpenWikiLink?(target) },
            placeholder: prompt.isEmpty ? nil : NSAttributedString(
                string: prompt,
                attributes: [.foregroundColor: UIColor.placeholderText,
                             .font: UIFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)]
            ),
            header: header,
            onTextView: { [tagPills, navigator] textView in
                textView.inputAccessoryView = isEditable ? MarkdownKeyboardBar(textView: textView) : nil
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
            }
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

    // Mirrors Segno's editor defaults without importing its document/window UI.
    private var editorConfiguration: MarkdownEditorConfiguration {
        var configuration = MarkdownEditorConfiguration.default
        configuration.headings.topSpacingEm = [0.30, 0.26, 0.22, 0.18, 0.14, 0.10]
        configuration.textInsets = TextInsets(horizontal: 16, vertical: 16)
        configuration.codeBlock.fontSizeScale = 0.85
        configuration.codeBlock.paragraphSpacing = 2
        configuration.codeBlock.horizontalIndent = 12
        configuration.inlineCode.fontSizeScale = 0.85
        configuration.lists.indentPerLevel = 27.5
        configuration.lists.extraLineHeight = 2
        configuration.paragraph.spacingFactor = 0.25
        configuration.paragraph.lineHeightExtraSpacing = 2
        configuration.services.syntaxHighlighter = styleCache.syntaxHighlighter(
            codeFontName: codeFontName
        )
        configuration.services.latex = SwiftMathBridge()
        if let imageProvider {
            configuration.services.images = imageProvider
        }
        configuration.services.wikiLinks = AndesiteWikiLinks()
        configuration.rawSourceMode = rawSourceMode
        configuration.extensions = [HighlightExtension(), StrikethroughExtension()]
        return configuration
    }

}
