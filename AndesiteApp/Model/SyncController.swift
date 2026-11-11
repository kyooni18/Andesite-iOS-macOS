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
    /// Flush debounced vault preferences before the backend scans for changes.
    @ObservationIgnored var beforeSync: (() -> Void)?

    // MARK: Vault lifecycle

    func attach(_ vault: Vault, key: String) {
        detach()
        self.vault = vault
        vaultKey = key
        configuration = SyncConfiguration.load(for: key)
        hasToken = SyncCredentials.token(for: key) != nil
        if let setup = pendingSetup, setup.vaultPath == key {
            pendingSetup = nil
            try? save(server: setup.server, token: setup.token, interval: .live, remoteVault: setup.remoteVault)
        } else {
            restartSchedule()
        }
    }

    /// Sync settings for a vault about to be opened (one just downloaded),
    /// applied when it is attached.
    struct Setup {
        var vaultPath: String
        var server: String
        var token: String
        var remoteVault: String?
    }

    @ObservationIgnored var pendingSetup: Setup?

    // MARK: The server's vaults

    /// The names of the vaults on `server`, or nil when it hosts only one.
    /// `token` nil uses the open vault's saved token.
    func remoteVaults(server: String, token: String?) async throws -> [String]? {
        let client = try client(server: server, token: token)
        do {
            return try await client.vaults()
        } catch SyncTransportError.rejected(404, _) {
            return nil
        }
    }

    func createRemoteVault(_ name: String, server: String, token: String?) async throws {
        try await client(server: server, token: token).createVault(name)
    }

    private func client(server: String, token: String?) throws -> SyncClient {
        let saved = vaultKey.flatMap { SyncCredentials.token(for: $0) }
        guard let url = URL(string: server.trimmingCharacters(in: .whitespacesAndNewlines)),
              let token = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? saved else {
            throw SyncTransportError.invalidCredential
        }
        return try SyncClient(destination: url, token: token)
    }

    func detach() {
        schedule?.cancel()
        schedule = nil
        pushSoon?.cancel()
        pushSoon = nil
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
    func save(server: String, token: String?, interval: SyncInterval, remoteVault: String? = nil) throws(FieldErrors) {
        guard let key = vaultKey else { return }
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let newToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        var errors = FieldErrors()
        // SyncClient's own checks decide what is acceptable; a placeholder
        // stands in for whichever value is being checked on its own.
        let anyToken = String(repeating: "0", count: 64)
        let url = URL(string: server)
        if server.isEmpty {
            errors.server = String(localized: "Enter the server’s address.")
        } else if url.map({ (try? SyncClient(destination: $0, token: anyToken)) == nil }) ?? true {
            errors.server = String(localized: "Use an https:// address, or http:// for this Mac only (localhost or 127.0.0.1), with no path after the port.")
        }
        let tokenToCheck = newToken ?? SyncCredentials.token(for: key) ?? ""
        if tokenToCheck.isEmpty {
            errors.token = String(localized: "Enter the access token the server was started with.")
        } else if (try? SyncClient(destination: URL(string: "https://localhost")!, token: tokenToCheck)) == nil {
            errors.token = String(localized: "The token must be 64 hexadecimal digits (0–9, a–f), the server’s ANDESITE_API_TOKEN.")
        }
        guard errors.server == nil, errors.token == nil else { throw errors }
        if let newToken {
            do { try SyncCredentials.setToken(newToken, for: key) } catch {
                throw FieldErrors(token: String(localized: "The token could not be saved in the Keychain. \(error.localizedDescription)"))
            }
        }
        let configuration = SyncConfiguration(server: server, interval: interval, vault: remoteVault)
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

    /// Starts a sync, or a second one right after the current one, so a
    /// change made during a sync is never left behind.
    func syncNow() {
        if isSyncing { syncAgain = true; return }
        Task { await runSync() }
    }

    /// Told about every change to the vault. In live mode, a sync follows a
    /// moment after the changes stop, so a burst of edits goes up together.
    /// Changes a sync itself applied are skipped.
    func vaultChanged() {
        guard configuration?.interval == .live, isConfigured, !isApplying else { return }
        pushSoon?.cancel()
        pushSoon = Task { [weak self] in
            try? await Task.sleep(for: Self.pushDelay)
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    private static let pushDelay = Duration.seconds(1)

    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private var isApplying = false
    @ObservationIgnored private var pushSoon: Task<Void, Never>?

    /// One sync, then any that were asked for while it ran.
    private func runSync() async {
        guard !isSyncing else { syncAgain = true; return }
        isSyncing = true
        repeat {
            syncAgain = false
            guard let vault, let configuration, let key = vaultKey,
                  let url = URL(string: configuration.server), let token = SyncCredentials.token(for: key) else { break }
            let generation = self.generation
            let outcome: Outcome
            do {
                beforeSync?()
                outcome = .succeeded(.now, try await vault.sync(with: url, token: token, vault: configuration.vault))
            } catch {
                outcome = .failed(.now, Self.describe(error, server: url))
            }
            guard self.generation == generation else { return }
            lastOutcome = outcome
            if case .succeeded(_, let report) = outcome, report.applied > 0 {
                // The vault reports the files the sync wrote as changes;
                // they are not edits to send back.
                isApplying = true
                onApplied?()
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    self?.isApplying = false
                }
            }
        } while syncAgain
        isSyncing = false
    }

    // MARK: App lifecycle (iOS)

    /// Stops automatic syncing while the app is in the background. The
    /// settings stay; a sync already running finishes.
    func suspend() {
        schedule?.cancel()
        schedule = nil
        pushSoon?.cancel()
        pushSoon = nil
    }

    /// Restarts automatic syncing after `suspend`, with a sync at once.
    func resume() {
        guard isConfigured else { return }
        restartSchedule(syncNow: true)
    }

    /// Syncs once and waits for it (background time, pull to refresh).
    /// False if the vault doesn't sync or the sync failed.
    @discardableResult
    func syncAndWait(timeout: Duration = .seconds(25)) async -> Bool {
        guard isConfigured else { return false }
        let clock = ContinuousClock(), deadline = clock.now + timeout
        while isSyncing, clock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        await runSync()
        return !lastSyncFailed
    }

    private func restartSchedule(syncNow startNow: Bool = false) {
        schedule?.cancel()
        schedule = nil
        pushSoon?.cancel()
        pushSoon = nil
        generation = UUID()
        isSyncing = false
        syncAgain = false
        guard isConfigured, let configuration else { return }
        switch configuration.interval {
        case .manual:
            if startNow { syncNow() }
        case .live:
            schedule = Task { [weak self] in await self?.followServer() }
        default:
            let seconds = configuration.interval.rawValue
            schedule = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.runSync()
                    try? await Task.sleep(for: .seconds(seconds))
                }
            }
        }
    }

    /// Live mode: sync, then keep one request open until the server has
    /// another device's changes, and sync again. After a failure, waits
    /// longer each time (up to a minute) before trying again.
    private func followServer() async {
        var retryDelay = 0
        while !Task.isCancelled {
            await runSync()
            if Task.isCancelled { return }
            if lastSyncFailed {
                retryDelay = min(max(retryDelay * 2, 2), 60)
                try? await Task.sleep(for: .seconds(retryDelay))
                continue
            }
            retryDelay = 0
            guard let vault, let configuration, let key = vaultKey, let url = URL(string: configuration.server),
                  let token = SyncCredentials.token(for: key),
                  let client = try? SyncClient(destination: url, token: token, vault: configuration.vault) else { return }
            // Returns early when the server has changes; an error (server
            // gone, network change) falls through to a sync that reports it.
            do { _ = try await client.waitForChanges(vault, seconds: 25) } catch {
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    static func describe(_ error: Error, server: URL) -> String {
        let host = server.host(percentEncoded: false) ?? server.absoluteString
        switch error {
        case SyncTransportError.rejected(401, _), SyncTransportError.rejected(403, _):
            return String(localized: "The server refused the access token. Check that it matches the server’s ANDESITE_API_TOKEN.")
        case SyncTransportError.rejected(let status, let message):
            return String(localized: "The server answered \(status)\(message.isEmpty ? "" : ": \(message)").")
        case SyncTransportError.invalidResponse:
            return "\(host) answered, but not like an Andesite server. Check the address."
        case let error as URLError where [.cannotConnectToHost, .cannotFindHost, .timedOut, .notConnectedToInternet,
                                           .networkConnectionLost, .dnsLookupFailed].contains(error.code):
            return String(localized: "Couldn’t reach \(host). Check that the server is running and this Mac is online.")
        case let error as URLError where error.code == .serverCertificateUntrusted || error.code == .secureConnectionFailed:
            return String(localized: "The secure connection to \(host) failed. Check its HTTPS certificate.")
        default:
            return error.localizedDescription
        }
    }
}
