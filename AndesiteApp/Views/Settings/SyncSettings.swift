import SwiftUI

/// Where the open vault syncs to. Edits are a draft until Save, which checks
/// them and then syncs once; Revert discards the draft. The token is kept in
/// the Keychain and never shown again.
struct SyncSettings: View {
    @Environment(VaultModel.self) private var model
    @State private var server = ""
    @State private var token = ""
    @State private var interval = SyncInterval.live
    @State private var remote = RemoteVaultChoice.serverDefault
    @State private var isSaving = false
    @State private var serverError: String?
    @State private var tokenError: String?

    private var sync: SyncController { model.sync }

    var body: some View {
        Form {
            ServerAccountSettings()
            if let name = model.openCloudVaultName {
                // A server vault syncs by itself; there is nothing to set.
                Section("“\(name)”") {
                    Text("This vault lives on \(model.cloud.displayName) and syncs as notes change.")
                        .foregroundStyle(.secondary)
                    if sync.isConfigured { SyncStatusRow() }
                }
            } else if sync.isAvailable {
                connection
                actions
                if sync.isConfigured {
                    Section("Status") { SyncStatusRow() }
                }
            }
        }
        .formStyle(.grouped)
        // A grouped Form scrolls rather than reporting its height, so give the
        // tab room for the status section; it still scrolls if text grows.
        .frame(minHeight: 500)
        .onAppear(perform: revert)
        .onChange(of: model.vaultURL) { revert() }
        // A corrected field loses its old error straight away.
        .onChange(of: server) { serverError = nil }
        .onChange(of: token) { tokenError = nil }
    }

    private var connection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Server", text: $server, prompt: Text(verbatim: "https://notes.example.com"))
                    .multilineTextAlignment(.trailing)
                    .onSubmit(save)
                FieldNote(error: serverError,
                          help: "An https:// address, or http:// for a server on this Mac (localhost).")
            }
            VStack(alignment: .leading, spacing: 4) {
                SecureField("Access token", text: $token,
                            prompt: Text(sync.hasToken ? "Saved in Keychain" : "64 hexadecimal digits"))
                    .multilineTextAlignment(.trailing)
                    .onSubmit(save)
                FieldNote(error: tokenError,
                          help: sync.hasToken ? "Leave empty to keep the saved token."
                                              : "The ANDESITE_API_TOKEN the server was started with. Kept in your Keychain.")
            }
            RemoteVaultPicker(server: server, token: token, choice: $remote)
            Picker("Sync automatically", selection: $interval) {
                ForEach(SyncInterval.allCases) { Text($0.label).tag($0) }
            }
        } header: {
            Text("Sync “\(model.vaultName ?? "this vault")” with a server")
        }
    }

    private var actions: some View {
        Section {
            HStack {
                if sync.isConfigured {
                    Button("Turn Off Sync", role: .destructive, action: turnOff)
                        .help("Stop syncing this vault and forget its server and token. Notes on this Mac and on the server are kept.")
                }
                Spacer()
                Button("Revert", action: revert)
                    .disabled(!hasChanges)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasChanges || isSaving)
            }
        } footer: {
            if sync.isConfigured {
                Text("Turning off sync keeps every note, here and on the server.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var hasChanges: Bool {
        let saved = sync.configuration
        return server.trimmingCharacters(in: .whitespaces) != (saved?.server ?? "")
            || !token.isEmpty
            || interval != (saved?.interval ?? .live)
            || remote != RemoteVaultChoice(saved?.vault)
    }

    private func save() {
        guard hasChanges, !isSaving else { return }
        serverError = nil
        tokenError = nil
        let (server, token, interval, remote) = (server, token.isEmpty ? nil : token, interval, remote)
        isSaving = true
        Task {
            defer { isSaving = false }
            var name: String?
            switch remote {
            case .serverDefault: name = nil
            case .existing(let existing): name = existing
            case .create(let new):
                do { try await sync.createRemoteVault(new, server: server, token: token) } catch {
                    serverError = "Couldn’t create “\(new)” on the server. \(SyncController.describe(error, server: URL(string: server) ?? URL(fileURLWithPath: "/")))"
                    return
                }
                name = new
            }
            do {
                try sync.save(server: server, token: token, interval: interval, remoteVault: name)
                self.token = ""
                self.remote = RemoteVaultChoice(name)
            } catch let error as SyncController.FieldErrors {
                serverError = error.server
                tokenError = error.token
            } catch {
                serverError = error.localizedDescription
            }
        }
    }

    private func revert() {
        server = sync.configuration?.server ?? ""
        interval = sync.configuration?.interval ?? .live
        remote = RemoteVaultChoice(sync.configuration?.vault)
        token = ""
        serverError = nil
        tokenError = nil
    }

    private func turnOff() {
        sync.turnOff()
        revert()
    }
}

/// Guidance under a field, replaced by the field's error when it has one.
struct FieldNote: View {
    let error: String?
    let help: String

    var body: some View {
        Group {
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            } else {
                Text(help).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }
}
