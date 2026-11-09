import Foundation

/// How often a vault syncs on its own. Sync Now works in every case.
/// `live` syncs moments after a local edit and as soon as the server has
/// another device's changes; the others are seconds between syncs.
enum SyncInterval: Int, Codable, CaseIterable, Identifiable {
    case live = -1
    case manual = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .live: String(localized: "As changes happen")
        case .manual: String(localized: "Only when I choose Sync Now")
        case .oneMinute: String(localized: "Every minute")
        case .fiveMinutes: String(localized: "Every 5 minutes")
        case .fifteenMinutes: String(localized: "Every 15 minutes")
        }
    }
}

/// Where a vault syncs to. Stored per vault in preferences; the access token
/// is kept separately, in the Keychain (`SyncCredentials`).
struct SyncConfiguration: Codable, Equatable {
    var server: String
    var interval: SyncInterval
    /// Which of the server's vaults this one syncs with, when the server
    /// hosts several; nil is the server's only (or `main`) vault.
    var vault: String? = nil

    private static let key = "syncConfigurations"

    /// Keyed by the vault's path.
    static func load(for vault: String) -> SyncConfiguration? {
        all()[vault]
    }

    static func save(_ configuration: SyncConfiguration?, for vault: String) {
        var configurations = all()
        configurations[vault] = configuration
        UserDefaults.standard.set(try? JSONEncoder().encode(configurations), forKey: key)
    }

    private static func all() -> [String: SyncConfiguration] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: SyncConfiguration].self, from: data)) ?? [:]
    }
}
