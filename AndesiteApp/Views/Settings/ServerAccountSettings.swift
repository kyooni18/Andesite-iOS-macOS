import SwiftUI

/// The Andesite server for the whole app. Once connected, its vaults appear
/// in the vault menu by themselves. Edits are a draft until Connect.
struct ServerAccountSettings: View {
    @Environment(VaultModel.self) private var model
    @State private var server = ""
    @State private var token = ""
    @State private var serverError: String?
    @State private var tokenError: String?
    @State private var isConnecting = false

    private var cloud: CloudAccount { model.cloud }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Labeled("Server") {
                    TextField("Server", text: $server, prompt: Text(verbatim: "https://notes.example.com"))
                        .multilineTextAlignment(.trailing)
                        .keyboardTypeURL()
                        .onSubmit(connect)
                }
                FieldNote(error: serverError,
                          help: "An https:// address, or http:// for a server on this Mac (localhost).")
            }
            VStack(alignment: .leading, spacing: 4) {
                Labeled("Access token") {
                    SecureField("Access token", text: $token,
                                prompt: Text(cloud.hasToken ? "Saved in Keychain" : "64 hexadecimal digits"))
                        .multilineTextAlignment(.trailing)
                        .onSubmit(connect)
                }
                FieldNote(error: tokenError,
                          help: cloud.hasToken ? "Leave empty to keep the saved token."
                                               : "The ANDESITE_API_TOKEN the server was started with. Kept in your Keychain.")
            }
            HStack {
                if cloud.isConnected {
                    Button("Disconnect", role: .destructive) { cloud.disconnect(); revert() }
                        .help("Stop listing this server’s vaults. Vaults already on this Mac are kept.")
                }
                Spacer()
                if isConnecting { ProgressView().controlSize(.small) }
                Button(cloud.isConnected ? "Save" : "Connect", action: connect)
                    .disabled(!hasChanges || isConnecting)
            }
            #if os(iOS)
            // In an iOS form a row's tap goes to every button in it: keep
            // Disconnect and Save to their own taps.
            .buttonStyle(.borderless)
            #endif
        } header: {
            Text("Andesite Server")
        } footer: {
            Group {
                if let names = cloud.vaults {
                    Text(names.isEmpty ? "Connected. The server has no vaults yet."
                                       : "Connected. Its \(names.count) vaults are in the vault menu.")
                } else if let error = cloud.listError {
                    Label(error, systemImage: "exclamationmark.triangle")
                } else {
                    Text("Connect to see every vault on the server in the vault menu.")
                }
                #if os(iOS)
                if cloud.isConnected {
                    Text("Disconnecting stops listing the server’s vaults. Vaults already on this device are kept.")
                }
                #endif
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .onAppear(perform: revert)
        .onChange(of: server) { serverError = nil }
        .onChange(of: token) { tokenError = nil }
    }

    private var hasChanges: Bool {
        server.trimmingCharacters(in: .whitespaces) != (cloud.server ?? "") || !token.isEmpty
    }

    private func connect() {
        guard hasChanges, !isConnecting else { return }
        isConnecting = true
        let (server, token) = (server, token.isEmpty ? nil : token)
        Task {
            defer { isConnecting = false }
            do {
                try await cloud.connect(server: server, token: token)
                self.token = ""
            } catch let error as SyncController.FieldErrors {
                serverError = error.server
                tokenError = error.token
            } catch {
                serverError = error.localizedDescription
            }
        }
    }

    private func revert() {
        server = cloud.server ?? ""
        token = ""
        serverError = nil
        tokenError = nil
    }
}

/// A field's name beside it. A Mac form shows a text field's label by
/// itself; an iOS one shows only the placeholder, which disappears as
/// soon as something is typed.
private struct Labeled<Field: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let field: Field

    init(_ title: LocalizedStringKey, @ViewBuilder field: () -> Field) {
        self.title = title
        self.field = field()
    }

    var body: some View {
        #if os(iOS)
        LabeledContent(title) { field }
        #else
        field
        #endif
    }
}

private extension View {
    func keyboardTypeURL() -> some View {
        #if os(iOS)
        keyboardType(.URL)
        #else
        self
        #endif
    }
}

/// Guidance under a field, replaced by the field's error when it has one.
struct FieldNote: View {
    let error: String?
    let help: LocalizedStringKey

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
