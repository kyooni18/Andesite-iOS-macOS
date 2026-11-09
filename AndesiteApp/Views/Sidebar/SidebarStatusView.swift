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
        case .none: model.isOpening ? String(localized: "Opening…") : String(localized: "No vault open")
        case .indexing: String(localized: "Indexing…")
        case .ready: String(localized: "No documents")
        }
    }
}
