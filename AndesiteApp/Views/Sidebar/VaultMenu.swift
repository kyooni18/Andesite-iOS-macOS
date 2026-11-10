import SwiftUI

/// Shows the open vault's name; switches to one of the server's vaults or a
/// remembered folder, opens another, or closes this one.
struct VaultMenu: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            if model.cloud.isConnected {
                Section(model.cloud.displayName) {
                    if let names = model.cloud.vaults {
                        ForEach(names, id: \.self) { name in
                            Button {
                                model.openCloudVault(name)
                            } label: {
                                if name == model.openCloudVaultName { Label(name, systemImage: "checkmark") } else { Text(name) }
                            }
                        }
                        if names.isEmpty { Text("No vaults on the server") }
                    } else {
                        Text(model.cloud.listError ?? "Loading…")
                    }
                }
                Divider()
            }
            if !localRecents.isEmpty {
                Section("Recent Vaults") {
                    ForEach(localRecents, id: \.self) { url in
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
                Text(model.vaultName ?? String(localized: "Open Vault…"))
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(model.openCloudVaultName.map { "\($0) on \(model.cloud.displayName)" }
              ?? model.vaultURL?.path(percentEncoded: false) ?? String(localized: "Open a vault"))
    }

    /// Server vaults are listed under the server, not as folders.
    private var localRecents: [URL] { model.recentVaults.filter { !CloudVaults.contains($0) } }
}
