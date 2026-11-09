import SwiftUI

/// Shown when no vault is open.
struct WelcomeView: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        if model.isOpening {
            ProgressView("Opening vault…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("Welcome to Andesite", systemImage: "books.vertical")
            } description: {
                Text("Open a folder of Markdown notes to start writing.")
            } actions: {
                OpenVaultButton()
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
    }
}
