import SwiftUI

/// The open document: a conflict or missing-file notice when needed, then
/// the Markdown editor. The window title shows the name and save state.
struct DocumentEditorView: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        if let document = model.openDocument {
            VStack(spacing: 0) {
                if document.hasConflict {
                    ConflictBanner()
                } else if document.isMissing {
                    MissingDocumentBanner()
                }
                MarkdownEditor(text: text)
                    // A fresh editor per document: undo history never crosses documents.
                    .id(document.id)
            }
            .navigationTitle(document.title)
            .navigationSubtitle(document.isDirty ? "Edited" : document.path)
            .toolbar {
                ToolbarItem {
                    SaveButton()
                }
            }
        }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" },
                set: { model.openDocument?.text = $0 })
    }
}
