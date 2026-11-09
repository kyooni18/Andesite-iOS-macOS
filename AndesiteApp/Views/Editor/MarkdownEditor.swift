import SwiftUI
import AndesiteMarkdownUI

/// The one place the app touches the editor implementation (Segno's), so it
/// can be replaced without changing anything else. The text is Markdown source.
struct MarkdownEditor: View {
    @Binding var text: String
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize

    var body: some View {
        SegnoMarkdownEditor("Start writing…", text: $text, fontSize: fontSize)
    }
}
