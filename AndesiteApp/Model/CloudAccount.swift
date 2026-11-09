import Foundation
import Observation
import AndesiteCore

/// The Andesite server this Mac is connected to, for every vault on it.
/// Its vaults are listed automatically (and kept current while the app
/// runs); opening one keeps its notes in `CloudVaults` and syncs them.
@Observable @MainActor
final class CloudAccount {
    private(set) var server: String?
    private(set) var hasToken = false
    /// The server's vaults, by name; nil until listed.
    private(set) var vaults: [String]?
    /// Why the list couldn't be fetched, if it couldn't.
    private(set) var listError: String?

    var isConnected: Bool { server != nil && hasToken }

    /// A short name for menus: the server's host.
    var displayName: String {
        server.flatMap { URL(string: $0)?.host(percentEncoded: false) } ?? "Server"
    }

    private static let serverKey = "cloudServer"
    private static let credentialKey = "cloud-account"
    private static let refreshInterval = Duration.seconds(30)
    @ObservationIgnored private var refreshing: Task<Void, Never>?

    init() {
        server = UserDefaults.standard.string(forKey: Self.serverKey)
        hasToken = SyncCredentials.token(for: Self.credentialKey) != nil
        startRefreshing()
    }

    var token: String? { SyncCredentials.token(for: Self.credentialKey) }

    /// Checks the address and token with the server, then remembers them.
    func connect(server: String, token: String?) async throws(SyncController.FieldErrors) {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? self.token ?? ""
        var errors = SyncController.FieldErrors()
        let anyToken = String(repeating: "0", count: 64)
        if server.isEmpty {
            errors.server = String(localized: "Enter the server’s address.")
        } else if URL(string: server).map({ (try? SyncClient(destination: $0, token: anyToken)) == nil }) ?? true {
            errors.server = String(localized: "Use an https:// address, or http:// for this Mac only (localhost or 127.0.0.1), with no path after the port.")
        }
        if token.isEmpty {
            errors.token = String(localized: "Enter the access token the server was started with.")
        } else if (try? SyncClient(destination: URL(string: "https://localhost")!, token: token)) == nil {
            errors.token = String(localized: "The token must be 64 hexadecimal digits (0–9, a–f), the server’s ANDESITE_API_TOKEN.")
        }
        guard errors.server == nil, errors.token == nil else { throw errors }
        let url = URL(string: server)!
        let listed: [String]
        do {
            listed = try await SyncClient(destination: url, token: token).vaults()
        } catch SyncTransportError.rejected(401, _), SyncTransportError.rejected(403, _) {
            throw SyncController.FieldErrors(token: String(localized: "The server refused this token."))
        } catch {
            throw SyncController.FieldErrors(server: SyncController.describe(error, server: url))
        }
        do { try SyncCredentials.setToken(token, for: Self.credentialKey) } catch {
            throw SyncController.FieldErrors(token: String(localized: "The token could not be saved in the Keychain. \(error.localizedDescription)"))
        }
        UserDefaults.standard.set(server, forKey: Self.serverKey)
        self.server = server
        hasToken = true
        vaults = listed
        listError = nil
        startRefreshing()
    }

    /// Forgets the server. Vaults already on this Mac stay as they are.
    func disconnect() {
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        SyncCredentials.removeToken(for: Self.credentialKey)
        server = nil
        hasToken = false
        vaults = nil
        listError = nil
        refreshing?.cancel()
    }

    func refresh() async {
        guard let server, let url = URL(string: server), let token,
              let client = try? SyncClient(destination: url, token: token) else { return }
        do {
            let listed = try await client.vaults()
            guard self.server == server else { return }
            vaults = listed
            listError = nil
        } catch {
            guard self.server == server else { return }
            listError = SyncController.describe(error, server: url)
        }
    }

    /// The folder on this Mac for the server vault `name`.
    func folder(for name: String) throws -> URL {
        guard let server, let url = URL(string: server) else { throw SyncTransportError.invalidCredential }
        return try CloudVaults.folder(server: url, vault: name)
    }

    private func startRefreshing() {
        refreshing?.cancel()
        guard isConnected else { return }
        refreshing = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }
}
