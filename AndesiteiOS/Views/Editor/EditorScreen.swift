import SwiftUI
import AndesiteCore
import AndesiteMarkdownUI

/// The active tab's note: a conflict or missing-file notice when needed,
/// then the Mac's Markdown editor with the title scrolling above the text
/// (and a formatting bar above the keyboard). An empty tab shows a start
/// page.
struct EditorScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    @AppStorage("ios.readingMode") private var isReading = false
    @State private var navigator = MarkdownEditorNavigator()
    @State private var showsFind = false
    @State private var replacesText = false
    @State private var findQuery = ""
    @State private var replacement = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var modeDim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let document = model.openDocument {
                VStack(spacing: 0) {
                    noteToolbar
                    NotePathBar(path: document.path)
                    if document.hasConflict {
                        ConflictBanner()
                    } else if document.isMissing {
                        MissingDocumentBanner()
                    }
                    // The title is part of the scrolling page, above the
                    // text, as on the Mac.
                    MarkdownEditor(header: title(document),
                                   text: text, isEditable: !isReading, allowsReadOnlyTaskCheckboxToggling: true,
                                   navigator: navigator,
                                   openWikiLink: openWikiLink, openTag: { state.tagSheet = $0 },
                                   reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                                   didReveal: { model.revealRequest = nil },
                                   onTopLineChange: { inspector.visibleLine = $0 },
                                   embeds: model.embedResolver(from: document.path))
                        // A fresh editor per note: undo history never crosses notes.
                        .id(document.id)
                        .opacity(modeDim ? 0 : 1)
                        .overlay(alignment: .bottomTrailing) {
                            if showsFind {
                                NoteFindPanel(navigator: navigator, query: $findQuery, replacement: $replacement,
                                              replacesText: $replacesText, isReading: isReading,
                                              noteText: document.text, close: { showsFind = false })
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: showsFind)
                }
                .background(Color(uiColor: .systemBackground))
            } else {
                StartPage()
            }
        }
        .background(InspectorUpdater())
        .onChange(of: model.openDocument?.id) { showsFind = false }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" }, set: { model.edit($0) })
    }

    private func openWikiLink(_ target: String) {
        Task { await model.openWikiLink(target) }
    }

    private func title(_ document: OpenDocument) -> AnyView {
        if isReading {
            return AnyView(Text(document.title)
                .font(.system(size: 26, weight: .bold))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .accessibilityAddTraits(.isHeader))
        }
        return AnyView(TitleField(document: document).environment(model))
    }

    /// Read/write: the page dips out, flips while hidden, and fades back in.
    private func switchMode() {
        showsFind = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard !reduceMotion else { isReading.toggle(); return }
        withAnimation(.easeOut(duration: 0.12)) { modeDim = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(130))
            isReading.toggle()
            withAnimation(.easeInOut(duration: 0.24)) { modeDim = false }
        }
    }

    private var noteToolbar: some View {
        HStack(spacing: 0) {
            BarButton(systemImage: "chevron.backward", label: "Back") { model.goBack() }
                .disabled(!model.canGoBack)
            BarButton(systemImage: "chevron.forward", label: "Forward") { model.goForward() }
                .disabled(!model.canGoForward)
            Spacer(minLength: 0)
            BarButton(systemImage: "magnifyingglass", label: "Find in Note") {
                showsFind.toggle()
            }
            .keyboardShortcut("f")
            .accessibilityAddTraits(showsFind ? .isSelected : [])
            BarButton(systemImage: isReading ? "square.and.pencil" : "book",
                      label: isReading ? "Switch to Write Mode" : "Switch to Read Mode") {
                switchMode()
            }
            // Scoped to this button, so only its icon animates.
            .animation(.snappy(duration: 0.25), value: isReading)
            .accessibilityValue(isReading ? Text("Read Mode") : Text("Write Mode"))
            NoteMenu()
        }
        .padding(.horizontal, 8)
        .background(.background)
        .overlay(alignment: .bottom) { Divider() }
    }

}

/// An empty tab: recent notes to pick up, or a new one.
private struct StartPage: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        let recent = state.openVault.map { vault in
            state.recents.ids(in: vault).compactMap { id in model.documents.first { $0.id == id } }
        } ?? []
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Image(systemName: "doc.text").font(.system(size: 40, weight: .light)).foregroundStyle(.tertiary)
            Text(model.isOpening || model.indexState == .indexing && model.documents.isEmpty ? "Opening…" : "No Note Open")
                .font(.title3.weight(.semibold))
            HStack(spacing: 10) {
                Button {
                    Task {
                        await model.createUntitledDocument(in: model.currentFolder)
                        state.showEditor()
                    }
                } label: { Label("New Note", systemImage: "square.and.pencil") }
                .buttonStyle(.borderedProminent)
                Button {
                    withAnimation(WorkspaceView.panel) { state.showsSidebar = true }
                } label: { Label("Browse", systemImage: "sidebar.leading") }
                .buttonStyle(.bordered)
            }
            .disabled(model.vaultURL == nil)
            Button { state.showGraph() } label: {
                Label("Open Graph", systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .disabled(model.vaultURL == nil)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                    ForEach(recent.prefix(6), id: \.id) { document in
                        Button { state.openDocument(document.id) } label: {
                            NoteRowLabel(title: document.displayTitle, folder: document.folder)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
                .frame(maxWidth: 360)
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
