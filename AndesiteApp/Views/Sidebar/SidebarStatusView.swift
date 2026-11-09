import SwiftUI

/// Shown over the sidebar while the first index runs or when the vault is empty.
struct SidebarStatusView: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        if model.documents.isEmpty {
            switch model.indexState {
            case .indexing, .none:
                ProgressView("Indexing…")
                    .controlSize(.small)
            case .ready:
                ContentUnavailableView("No Documents", systemImage: "doc.text",
                                       description: Text("This vault has no Markdown files yet."))
            }
        }
    }
}
