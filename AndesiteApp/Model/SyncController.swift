import Foundation
import Observation
import AndesiteCore

/// Syncs the open vault with an `andesite-server`: on request, and on the
/// schedule in its `SyncConfiguration`. One sync runs at a time; results
/// that arrive after the vault closed or the settings changed are dropped.
@Observable @MainActor
final class SyncController {
    enum Outcome: Equatable {
        case succeeded(Date, SyncReport)
        case failed(Date, String)
    }

    /// Settings values that cannot be used, and why, per field.
    struct FieldErrors: Error, Equatable {
        var server: String?
        var token: String?
    }

    /// The saved settings for the open vault, or nil when it does not sync.
    private(set) var configuration: SyncConfiguration?
    private(set) var hasToken = false
    private(set) var isSyncing = false
    private(set) var lastOutcome: Outcome?
    /// True while a vault is open; settings can only be changed then.
    var isAvailable: Bool { vault != nil }

    var isConfigured: Bool { configuration != nil && hasToken }
    var lastSyncFailed: Bool { if case .failed = lastOutcome { true } else { false } }

    @ObservationIgnored private var vault: Vault?
    @ObservationIgnored private var vaultKey: String?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var schedule: Task<Void, Never>?
    /// Told when a sync changed documents, so open editors can catch up.
    @ObservationIgnored var onApplied: (() -> Void)?

    // MARK: Vault lifecycle

    func attach(_ vault: Vault, key: String) {
        detach()
        self.vault = vault
        vaultKey = key
        configuration = SyncConfiguration.load(for: key)
        hasToken = SyncCredentials.token(for: key) != nil
        restartSchedule()
    }

    func detach() {
        schedule?.cancel()
        schedule = nil
        generation = UUID()
        vault = nil
        vaultKey = nil
        configuration = nil
        hasToken = false
        isSyncing = false
        lastOutcome = nil
    }

    // MARK: Settings

    /// Checks and saves new settings, then syncs once to confirm them.
    /// `token` nil keeps the stored token.
    func save(server: String, token: String?, interval: SyncInterval) throws(FieldErrors) {
        guard let key = vaultKey else { return }
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let newToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        var errors = FieldErrors()
        // SyncClient's own checks decide what is acceptable; a placeholder
        // stands in for whichever value is being checked on its own.
        let anyToken = String(repeating: "0", count: 64)
        let url = URL(string: server)
        if server.isEmpty {
            errors.server = "Enter the server’s address."
        } else if url.map({ (try? SyncClient(destination: $0, token: anyToken)) == nil }) ?? true {
            errors.server = "Use an https:// address, or http:// for this Mac only (localhost or 127.0.0.1), with no path after the port."
        }
        let tokenToCheck = newToken ?? SyncCredentials.token(for: key) ?? ""
        if tokenToCheck.isEmpty {
            errors.token = "Enter the access token the server was started with."
        } else if (try? SyncClient(destination: URL(string: "https://localhost")!, token: tokenToCheck)) == nil {
            errors.token = "The token must be 64 hexadecimal digits (0–9, a–f), the server’s ANDESITE_API_TOKEN."
        }
        guard errors.server == nil, errors.token == nil else { throw errors }
        if let newToken {
            do { try SyncCredentials.setToken(newToken, for: key) } catch {
                throw FieldErrors(token: "The token could not be saved in the Keychain. \(error.localizedDescription)")
            }
        }
        let configuration = SyncConfiguration(server: server, interval: interval)
        SyncConfiguration.save(configuration, for: key)
        self.configuration = configuration
        hasToken = true
        lastOutcome = nil
        restartSchedule(syncNow: true)
    }

    /// Stops syncing this vault and forgets its server and token. The notes
    /// on this Mac and on the server stay as they are.
    func turnOff() {
        guard let key = vaultKey else { return }
        SyncConfiguration.save(nil, for: key)
        SyncCredentials.removeToken(for: key)
        configuration = nil
        hasToken = false
        lastOutcome = nil
        restartSchedule()
    }

    // MARK: Syncing

    func syncNow() {
        guard !isSyncing, let vault, let configuration, let key = vaultKey,
              let url = URL(string: configuration.server), let token = SyncCredentials.token(for: key) else { return }
        let generation = self.generation
        isSyncing = true
        Task {
            let outcome: Outcome
            do {
                let report = try await vault.sync(with: url, token: token)
                outcome = .succeeded(.now, report)
            } catch {
                outcome = .failed(.now, Self.describe(error, server: url))
            }
            guard self.generation == generation else { return }
            isSyncing = false
            lastOutcome = outcome
            if case .succeeded(_, let report) = outcome, report.applied > 0 { onApplied?() }
        }
    }

    private func restartSchedule(syncNow startNow: Bool = false) {
        schedule?.cancel()
        schedule = nil
        generation = UUID()
        isSyncing = false
        guard isConfigured, let configuration else { return }
        let seconds = configuration.interval.rawValue
        if seconds == 0 {
            if startNow { syncNow() }
            return
        }
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                self?.syncNow()
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    static func describe(_ error: Error, server: URL) -> String {
        let host = server.host(percentEncoded: false) ?? server.absoluteString
        switch error {
        case SyncTransportError.rejected(401, _), SyncTransportError.rejected(403, _):
            return "The server refused the access token. Check that it matches the server’s ANDESITE_API_TOKEN."
        case SyncTransportError.rejected(let status, let message):
            return "The server answered \(status)\(message.isEmpty ? "" : ": \(message)")."
        case SyncTransportError.invalidResponse:
            return "\(host) answered, but not like an Andesite server. Check the address."
        case let error as URLError where [.cannotConnectToHost, .cannotFindHost, .timedOut, .notConnectedToInternet,
                                           .networkConnectionLost, .dnsLookupFailed].contains(error.code):
            return "Couldn’t reach \(host). Check that the server is running and this Mac is online."
        case let error as URLError where error.code == .serverCertificateUntrusted || error.code == .secureConnectionFailed:
            return "The secure connection to \(host) failed. Check its HTTPS certificate."
        default:
            return error.localizedDescription
        }
    }
}
