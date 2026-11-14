import SwiftUI

/// What the preview of a `[[wiki link]]` shows: the note's title and the
/// start of its text (Markdown source).
public struct WikiLinkPreview {
    public var title: String
    public var text: String

    public init(title: String, text: String) {
        self.title = title
        self.text = text
    }
}

struct WikiLinkPreviewView: View {
    let preview: WikiLinkPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(preview.title)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            SegnoMarkdownEditor("", text: .constant(preview.text), isEditable: false, fontSize: 14)
        }
    }
}
