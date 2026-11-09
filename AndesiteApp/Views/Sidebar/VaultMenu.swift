import SwiftUI

/// Shows the open vault's name; switches to a remembered vault, opens
/// another, or closes this one.
struct VaultMenu: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            if !model.recentVaults.isEmpty {
                Section("Recent Vaults") {
                    ForEach(model.recentVaults, id: \.self) { url in
                        Button {
                            model.requestOpenVault(url)
                        } label: {
                            if url.standardizedFileURL == model.vaultURL?.standardizedFileURL {
                                Label(url.lastPathComponent, systemImage: "checkmark")
                            } else {
                                Text(url.lastPathComponent)
                            }
                        }
                        .help(url.path(percentEncoded: false))
                    }
                }
                Divider()
            }
            Button("Open Vault…") { VaultPicker.openVault(in: model) }
            if model.vaultURL != nil {
                Button("Close Vault") { model.requestCloseVault() }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(model.vaultName ?? "Open Vault…")
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(model.vaultURL?.path(percentEncoded: false) ?? "Open a vault")
    }
}
