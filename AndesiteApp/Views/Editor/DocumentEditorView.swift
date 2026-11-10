import SwiftUI

/// The active document: its path, a conflict or missing-file notice when
/// needed, its title, then the Markdown editor.
struct DocumentEditorView: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector

    var body: some View {
        if let document = model.openDocument {
            VStack(spacing: 0) {
                PathBar(document: document)
                Divider()
                if document.hasConflict {
                    ConflictBanner()
                } else if document.isMissing {
                    MissingDocumentBanner()
                }
                // The title is part of the scrolling page, above the text.
                MarkdownEditor(header: AnyView(TitleField(document: document).environment(model)),
                               text: text, openWikiLink: openWikiLink, openTag: { model.tagFilter = $0 },
                               reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                               didReveal: { model.revealRequest = nil },
                               onTopLineChange: { inspector.visibleLine = $0 },
                               embeds: model.embedResolver(from: document.path))
                    // A fresh editor per document: undo history never crosses documents.
                    .id(document.id)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    /// ⌘-click opens the link in a new tab, like the sidebar.
    private func openWikiLink(_ target: String) {
        let inNewTab = NSEvent.modifierFlags.contains(.command)
        Task { await model.openWikiLink(target, inNewTab: inNewTab) }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" },
                set: { model.edit($0) })
    }
}
