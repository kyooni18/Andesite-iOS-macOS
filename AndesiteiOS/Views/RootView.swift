import SwiftUI
import AndesiteCore
import QuickLook

/// Picks the layout by the space the window has: a navigation stack on
/// iPhone (and narrow iPad windows), a sidebar, editor and inspector on
/// iPad. The model holds all state, so switching between them (rotating,
/// resizing in Split View or Stage Manager) keeps everything.
struct RootView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var state = state
        @Bindable var model = model
        Group {
            if sizeClass == .compact {
                CompactRootView()
            } else {
                RegularRootView()
            }
        }
        .unsavedChangesAlert()
        .errorAlert()
        .sheet(isPresented: $state.showsSettings) { SettingsScreen() }
        .sheet(item: Binding(get: { state.tagSheet.map(TagRef.init) }, set: { state.tagSheet = $0?.tag })) { ref in
            NavigationStack { TaggedNotesView(tag: ref.tag) }
                .presentationDetents([.medium, .large])
        }
        .quickLookPreview($model.filePreview)
        .onChange(of: model.openDocument?.id) { state.noteOpened() }
        // A tag chosen in the shared inspector lists its notes.
        .onChange(of: model.tagFilter) { _, tag in
            guard let tag else { return }
            model.tagFilter = nil
            state.tagSheet = tag
        }
    }

    private struct TagRef: Identifiable {
        let tag: String
        var id: String { tag }
    }
}

/// iPhone: vaults › folders › note, each a screen of its own.
struct CompactRootView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        compactStack
            // On iPhone the inspector is a sheet over the note.
            .sheet(isPresented: Binding(get: { state.showsInspector && state.compactPath.last == .editor },
                                        set: { state.showsInspector = $0 })) {
                InspectorScreen()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
    }

    @ViewBuilder private var compactStack: some View {
        @Bindable var state = state
        NavigationStack(path: $state.compactPath) {
            VaultListView()
                .navigationDestination(for: AppState.Route.self) { route in
                    switch route {
                    case .folder(let path): FolderView(folder: path)
                    case .editor: EditorScreen()
                    case .graph: GraphScreen(mode: .global)
                    case .localGraph(let id): GraphScreen(mode: .local(id))
                    case .tag(let tag): TaggedNotesView(tag: tag)
                    }
                }
        }
    }
}

/// iPad: the vault's files in a sidebar, the note (or graph) beside it,
/// and the inspector on the right when there's room for it.
struct RegularRootView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        @Bindable var state = state
        NavigationSplitView(columnVisibility: $columns) {
            NavigationStack(path: $state.sidebarPath) {
                VaultListView()
                    .navigationDestination(for: AppState.Route.self) { route in
                        switch route {
                        case .folder: VaultSidebar()
                        case .tag(let tag): TaggedNotesView(tag: tag)
                        default: EmptyView()
                        }
                    }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        } detail: {
            NavigationStack {
                switch state.detail {
                case .editor: EditorScreen()
                case .graph: GraphScreen(mode: .global)
                case .localGraph(let id): GraphScreen(mode: .local(id))
                }
            }
            // The inspector is a collapsible right-hand column on iPad.
            .inspector(isPresented: $state.showsInspector) {
                InspectorScreen()
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 420)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}
