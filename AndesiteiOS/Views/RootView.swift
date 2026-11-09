import SwiftUI
import QuickLook
import AndesiteCore

/// The vault list until a vault is open, then the workspace: the sidebar
/// and the tabbed notes. One layout for iPhone and iPad; it adapts to the
/// window's width (rotation, Split View, Stage Manager) as it changes.
struct RootView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        @Bindable var state = state
        @Bindable var model = model
        Group {
            if state.openVault != nil || model.vaultURL != nil {
                WorkspaceView()
            } else {
                NavigationStack { VaultListView() }
            }
        }
        .unsavedChangesAlert()
        .errorAlert()
        .sheet(isPresented: $state.showsSettings) { SettingsScreen() }
        .sheet(isPresented: $state.showsVaultManager) {
            NavigationStack {
                VaultListView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { state.showsVaultManager = false } }
                    }
            }
        }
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
