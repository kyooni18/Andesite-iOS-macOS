import SwiftUI
import AndesiteMarkdownUI

/// The one place the app touches the editor implementation (Segno's), so it
/// can be replaced without changing anything else. The text is Markdown source.
struct MarkdownEditor: View {
    /// Above the text, scrolling with it.
    var header: AnyView?
    @Binding var text: String
    var isEditable = true
    var allowsReadOnlyTaskCheckboxToggling = false
    /// Optional external control for note actions such as Find on iOS.
    var navigator: MarkdownEditorNavigator?
    /// Called with a clicked `[[wiki link]]`'s target.
    var openWikiLink: ((String) -> Void)?
    /// What hovering or long-pressing a `[[wiki link]]` previews.
    var previewWikiLink: ((String) -> WikiLinkPreview?)?
    /// Called with a clicked `#tag`'s name.
    var openTag: ((String) -> Void)?
    /// A line to scroll to (a heading, a link); `didReveal` is called once done.
    var reveal: RevealRequest?
    var didReveal: (() -> Void)?
    /// Called with the first visible line (1-based) as the editor scrolls.
    var onTopLineChange: ((Int) -> Void)?
    /// Where the editor was last scrolled (restored on appear), and a callback
    /// that remembers the offset as it changes.
    var initialScrollOffset: CGFloat?
    var onScrollOffsetChange: ((CGFloat) -> Void)?
    /// Finds the file an `![[embed]]` names, so images show in the note.
    var embeds: (resolve: @Sendable (String) -> URL?, fingerprint: Int)?
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize
    @AppStorage(EditorSettings.fontNameKey) private var fontName = ""
    @AppStorage(EditorSettings.codeFontNameKey) private var codeFontName = ""
    @State private var fallbackNavigator = MarkdownEditorNavigator()

    private var activeNavigator: MarkdownEditorNavigator { navigator ?? fallbackNavigator }

    var body: some View {
        SegnoMarkdownEditor("", text: $text, isEditable: isEditable,
                            allowsReadOnlyTaskCheckboxToggling: allowsReadOnlyTaskCheckboxToggling,
                            fontName: resolvedFontName, fontSize: fontSize, codeFontName: resolvedCodeFontName,
                            onOpenWikiLink: openWikiLink, onOpenTag: openTag, navigator: activeNavigator, header: header,
                            imageURLForEmbed: embeds?.resolve, imageFingerprint: embeds?.fingerprint ?? 0,
                            wikiLinkPreview: previewWikiLink)
            .onAppear {
                activeNavigator.onTopLineChange = onTopLineChange
                activeNavigator.onScrollOffsetChange = onScrollOffsetChange
                if reveal == nil, let initialScrollOffset { activeNavigator.restoreOffset = initialScrollOffset }
            }
            .onChange(of: reveal, initial: true) { _, request in
                guard let request else { return }
                activeNavigator.reveal(line: request.line)
                didReveal?()
            }
    }

    private var resolvedCodeFontName: String {
        #if os(macOS)
        EditorSettings.defaultCodeFontName
        #else
        UIFont(name: codeFontName, size: fontSize) != nil ? codeFontName : ""
        #endif
    }

    /// The font name from Settings if an installed font has it, else the default.
    private var resolvedFontName: String {
        let name = fontName.trimmingCharacters(in: .whitespaces)
        #if os(macOS)
        guard !name.isEmpty, NSFont(name: name, size: fontSize) != nil else { return EditorSettings.defaultFontName }
        #else
        // iOS: "" is the system font (San Francisco, which UIFont can't name).
        guard !name.isEmpty, UIFont(name: name, size: fontSize) != nil else { return "" }
        #endif
        return name
    }
}
