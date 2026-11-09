import SwiftUI

/// The main window: the document sidebar beside the editor, or a welcome
/// screen when no vault is open.
struct ContentView: View {
    @Environment(VaultModel.self) private var model
    @State private var isCreatingDocument = false

    var body: some View {
        Group {
            if model.vaultURL == nil {
                WelcomeView()
            } else {
                NavigationSplitView {
                    DocumentSidebar()
                        .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 400)
                } detail: {
                    detail
                }
            }
        }
        .frame(minWidth: 700, minHeight: 420)
        .focusedSceneValue(\.newDocumentAction, model.vaultURL == nil ? nil : { isCreatingDocument = true })
        .sheet(isPresented: $isCreatingDocument) { NewDocumentSheet() }
        .unsavedChangesAlert()
        .errorAlert()
    }

    @ViewBuilder private var detail: some View {
        if model.openDocument != nil {
            DocumentEditorView()
        } else {
            NoSelectionView()
        }
    }
}
