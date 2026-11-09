import SwiftUI

/// The active document: its path, a conflict or missing-file notice when
/// needed, then the Markdown editor.
struct DocumentEditorView: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        if let document = model.openDocument {
            VStack(spacing: 0) {
                PathBar(vaultName: model.vaultName, document: document)
                Divider()
                if document.hasConflict {
                    ConflictBanner()
                } else if document.isMissing {
                    MissingDocumentBanner()
                }
                MarkdownEditor(text: text)
                    // A fresh editor per document: undo history never crosses documents.
                    .id(document.id)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" },
                set: { model.edit($0) })
    }
}
