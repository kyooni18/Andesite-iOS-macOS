import SwiftUI
import AndesiteMarkdownUI

/// The one place the app touches the editor implementation (Segno's), so it
/// can be replaced without changing anything else. The text is Markdown source.
struct MarkdownEditor: View {
    @Binding var text: String
    /// Called with a clicked `[[wiki link]]`'s target.
    var openWikiLink: ((String) -> Void)?
    /// Called with a clicked `#tag`'s name.
    var openTag: ((String) -> Void)?
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize
    @AppStorage(EditorSettings.fontNameKey) private var fontName = ""

    var body: some View {
        SegnoMarkdownEditor("Start writing…", text: $text, fontName: resolvedFontName, fontSize: fontSize,
                            onOpenWikiLink: openWikiLink, onOpenTag: openTag)
    }

    /// The font name from Settings if an installed font has it, else the default.
    private var resolvedFontName: String {
        let name = fontName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, NSFont(name: name, size: fontSize) != nil else { return EditorSettings.defaultFontName }
        return name
    }
}
