import SwiftUI
import AndesiteMarkdownUI

/// The active document: its path, a conflict or missing-file notice when
/// needed, its title, then the Markdown editor.
struct DocumentEditorView: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    @State private var navigator = MarkdownEditorNavigator()
    @State private var showsFind = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                               text: text, navigator: navigator, openWikiLink: openWikiLink,
                               previewWikiLink: { [path = document.path] in model.wikiLinkPreview($0, from: path) }, openTag: { model.tagFilter = $0 },
                               reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                               didReveal: { model.revealRequest = nil },
                               onTopLineChange: { inspector.visibleLine = $0 },
                               initialScrollOffset: model.scrollOffsets[model.scrollKey(document: document)],
                               onScrollOffsetChange: { [key = model.scrollKey(document: document)] in model.scrollOffsets[key] = $0 },
                               embeds: model.embedResolver(from: document.path))
                    // A fresh editor per document: undo history never crosses documents.
                    .id(model.scrollKey(document: document))
                    .overlay(alignment: .topTrailing) {
                        if showsFind {
                            NoteFindBar(navigator: navigator, noteText: document.text, isEditable: true,
                                        close: { showsFind = false })
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: showsFind)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .focusedSceneValue(\.findInNoteAction, { showsFind = true })
            .onChange(of: document.id) { showsFind = false }
            .onAppear { navigator.onFindRequested = { showsFind = true } }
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
