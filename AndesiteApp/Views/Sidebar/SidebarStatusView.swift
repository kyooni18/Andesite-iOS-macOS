import SwiftUI

/// A short note over the sidebar when there is nothing to list yet.
struct SidebarStatusView: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        if model.documents.isEmpty, let message {
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
        }
    }

    private var message: String? {
        switch model.indexState {
        case .none: model.isOpening ? "Opening…" : "No vault open"
        case .indexing: "Indexing…"
        case .ready: "No documents"
        }
    }
}
