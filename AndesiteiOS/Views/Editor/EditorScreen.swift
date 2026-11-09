import SwiftUI
import AndesiteCore

/// The open note, edge to edge: a conflict or missing-file notice when
/// needed, its title, then the Markdown editor (with its formatting bar
/// above the keyboard). Back and forward follow the note history; the
/// other open notes are a menu away instead of a tab strip.
struct EditorScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var state = state
        Group {
            if let document = model.openDocument {
                VStack(spacing: 0) {
                    if document.hasConflict {
                        ConflictBanner()
                    } else if document.isMissing {
                        MissingDocumentBanner()
                    }
                    TitleField(document: document)
                        .padding(.top, -8)
                        .frame(maxWidth: 800)
                    MarkdownEditor(text: text, openWikiLink: openWikiLink, openTag: { state.tagSheet = $0 },
                                   reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                                   didReveal: { model.revealRequest = nil },
                                   onTopLineChange: { inspector.visibleLine = $0 })
                        // A fresh editor per note: undo history never crosses notes.
                        .id(document.id)
                }
                .background(Color(uiColor: .systemBackground))
                .navigationTitle(document.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarTitleMenu { titleMenu(document) }
            } else {
                ContentUnavailableView {
                    Label(model.vaultURL == nil ? "No Vault Open" : "No Note Open", systemImage: "doc.text")
                } description: {
                    Text(model.vaultURL == nil ? "Choose a vault to start writing." : "Choose a note, or write a new one.")
                } actions: {
                    if model.vaultURL != nil {
                        Button("New Note") { newNote() }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .toolbar { toolbar }
        .inspector(isPresented: $state.showsInspector) {
            InspectorScreen()
                .inspectorColumnWidth(min: 260, ideal: 320, max: 420)
        }
        .background(InspectorUpdater())
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if model.openDocument != nil {
                if sizeClass != .compact {
                    Button { model.goBack() } label: { Label("Back", systemImage: "chevron.backward") }
                        .disabled(!model.canGoBack)
                    Button { model.goForward() } label: { Label("Forward", systemImage: "chevron.forward") }
                        .disabled(!model.canGoForward)
                }
                OpenNotesMenu()
                Button { state.showsInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
            }
        }
        if model.openDocument != nil, sizeClass == .compact {
            ToolbarItemGroup(placement: .bottomBar) {
                Button { model.goBack() } label: { Label("Back", systemImage: "chevron.backward") }
                    .disabled(!model.canGoBack)
                Button { model.goForward() } label: { Label("Forward", systemImage: "chevron.forward") }
                    .disabled(!model.canGoForward)
                Spacer()
                SyncStatusButton()
                Spacer()
                Button { newNote() } label: { Label("New Note", systemImage: "square.and.pencil") }
            }
        }
    }

    @ViewBuilder private func titleMenu(_ document: OpenDocument) -> some View {
        Button { model.renamingPath = document.path } label: { Label("Rename", systemImage: "pencil") }
        Button { state.movingPath = document.path } label: { Label("Move…", systemImage: "folder") }
        if let url = model.fileURL(document.path) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        Button { state.showLocalGraph(document.id) } label: {
            Label("Local Graph", systemImage: "point.3.connected.trianglepath.dotted")
        }
        Button { Task { await model.save() } } label: { Label("Save Now", systemImage: "square.and.arrow.down") }
            .disabled(!model.hasUnsavedChanges)
        Divider()
        Button(role: .destructive) { model.deletionRequest = document.path } label: { Label("Delete", systemImage: "trash") }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" }, set: { model.edit($0) })
    }

    private func openWikiLink(_ target: String) {
        Task { await model.openWikiLink(target) }
    }

    private func newNote() {
        Task {
            await model.createUntitledDocument(in: model.currentFolder)
            state.showEditor()
        }
    }
}

/// The notes open at once (the Mac's tabs; "Open in New Tab" in a note's
/// context menu adds one): switch to one, or close this one.
struct OpenNotesMenu: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            Section("Open Notes") {
                ForEach(model.tabs.filter { $0.document != nil }) { tab in
                    Button {
                        model.activateTab(tab.id)
                    } label: {
                        if tab.id == model.activeTabID {
                            Label(tab.title + (tab.needsSaving ? " •" : ""), systemImage: "checkmark")
                        } else {
                            Text(tab.title + (tab.needsSaving ? " •" : ""))
                        }
                    }
                }
            }
            if model.tabs.count > 1 {
                Button { model.requestCloseTab() } label: { Label("Close This Note", systemImage: "xmark.square") }
            }
        } label: {
            Label("Open Notes", systemImage: "square.on.square")
        }
        .accessibilityHint("Switch between the notes you have open")
    }
}
