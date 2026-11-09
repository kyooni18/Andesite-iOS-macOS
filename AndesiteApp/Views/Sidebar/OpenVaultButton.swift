import SwiftUI

/// Shows the folder picker and opens the chosen vault.
struct OpenVaultButton: View {
    @Environment(VaultModel.self) private var model
    var title = "Open Vault…"

    var body: some View {
        Button {
            Task {
                if let url = await VaultPicker.chooseVault() { model.requestOpenVault(url) }
            }
        } label: {
            Label(title, systemImage: "folder")
        }
        .help("Open Vault (⌘O)")
    }
}
