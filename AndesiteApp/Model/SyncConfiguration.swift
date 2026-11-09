import Foundation

/// How often a vault syncs on its own. Sync Now works in every case.
enum SyncInterval: Int, Codable, CaseIterable, Identifiable {
    case manual = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .manual: "Only when I choose Sync Now"
        case .oneMinute: "Every minute"
        case .fiveMinutes: "Every 5 minutes"
        case .fifteenMinutes: "Every 15 minutes"
        }
    }
}

/// Where a vault syncs to. Stored per vault in preferences; the access token
/// is kept separately, in the Keychain (`SyncCredentials`).
struct SyncConfiguration: Codable, Equatable {
    var server: String
    var interval: SyncInterval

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
