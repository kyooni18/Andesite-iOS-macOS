import SwiftUI

/// Which vault on the server a vault syncs with.
enum RemoteVaultChoice: Hashable {
    /// The server's only vault (or the one called "main").
    case serverDefault
    case existing(String)
    /// A new vault on the server, made when the settings are saved.
    case create(String)

    init(_ name: String?) { self = name.map { .existing($0) } ?? .serverDefault }
}

/// Lists the vaults on the server once the address and token are filled in.
/// Hidden for a server that hosts a single vault.
struct RemoteVaultPicker: View {
    @Environment(VaultModel.self) private var model
    let server: String
    /// The typed token, or empty to use the saved one.
    let token: String
    @Binding var choice: RemoteVaultChoice
    @State private var names: [String]?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let names {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Vault on server", selection: $choice) {
                        ForEach(names, id: \.self) { Text($0).tag(RemoteVaultChoice.existing($0)) }
                        if let newName, !names.contains(newName) {
                            Divider()
                            Text("New Vault “\(newName)”").tag(RemoteVaultChoice.create(newName))
                        }
                        // Keeps a saved choice selectable while the list is loading or changed.
                        if case .existing(let saved) = choice, !names.contains(saved) {
                            Text(saved).tag(choice)
                        }
                    }
                    Text("This server keeps several vaults. Choose the one this vault matches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let loadError {
                Label(loadError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: "\(server)\n\(token)") { await load() }
    }

    private var newName: String? { model.vaultName }

    private func load() async {
        // Wait until typing pauses before asking the server.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        loadError = nil
        do {
            let listed = try await model.sync.remoteVaults(server: server, token: token.isEmpty ? nil : token)
            guard !Task.isCancelled else { return }
            names = listed
            // Preselect a server vault with this vault's name.
            if let listed, choice == .serverDefault {
                if let newName, listed.contains(newName) { choice = .existing(newName) }
                else if let newName { choice = .create(newName) }
            }
        } catch {
            guard !Task.isCancelled else { return }
            names = nil
            if !server.isEmpty, model.sync.hasToken || !token.isEmpty {
                loadError = String(localized: "Couldn’t list the server’s vaults. Check the address and token.")
            }
        }
    }
}
