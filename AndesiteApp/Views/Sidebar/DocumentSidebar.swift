import SwiftUI
import AndesiteCore

/// The vault's Markdown documents as a flat list, ordered by path.
struct DocumentSidebar: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        List(selection: selection) {
            ForEach(model.documents, id: \.id) { document in
                DocumentRow(document: document)
                    .tag(document.id)
            }
        }
        .overlay { SidebarStatusView() }
        .navigationTitle(model.vaultName ?? "Andesite")
        .toolbar {
            ToolbarItem {
                OpenVaultButton()
            }
        }
    }

    /// Selection goes through the model, which may first ask about unsaved edits.
    private var selection: Binding<Data?> {
        Binding(get: { model.selection }, set: { model.requestSelection($0) })
    }
}
