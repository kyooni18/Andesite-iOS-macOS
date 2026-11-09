import Foundation

/// Remembers opened vaults across launches in UserDefaults, as
/// security-scoped bookmarks (the App Sandbox needs them to reopen a
/// folder). Most recent first; the first one reopens at launch unless the
/// user closed it.
enum VaultBookmark {
    private static let recentKey = "recentVaultBookmarks"
    private static let reopenKey = "reopensLastVault"
    private static let legacyKey = "lastVaultBookmark"
    static let limit = 10

    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif

    /// Records `url` as the most recently opened vault and reopens it at launch.
    static func remember(_ url: URL) {
        // A cloud vault lives in the app's own container, which needs (and
        // may refuse) no security scope.
        guard let data = (try? url.bookmarkData(options: creationOptions)) ?? (try? url.bookmarkData()) else { return }
        let others = stored.filter { resolve($0)?.standardizedFileURL != url.standardizedFileURL }
        store([data] + others.prefix(limit - 1))
        defaults.set(true, forKey: reopenKey)
    }

    /// The user closed the vault: keep it in the list, but don't reopen it.
    static func closedVault() {
        defaults.set(false, forKey: reopenKey)
    }

    static func remove(_ url: URL) {
        store(stored.filter { resolve($0)?.standardizedFileURL != url.standardizedFileURL })
    }

    /// The vault to reopen at launch, if any.
    static func restore() -> URL? {
        defaults.bool(forKey: reopenKey) ? recent().first : nil
    }

    /// Remembered vaults that still resolve, most recent first.
    static func recent() -> [URL] {
        stored.compactMap(resolve)
    }

    // MARK: Storage

    private static var defaults: UserDefaults { .standard }

    private static var stored: [Data] {
        if let list = defaults.array(forKey: recentKey) as? [Data] { return list }
        // Before the list existed, only the last vault was kept.
        if let last = defaults.data(forKey: legacyKey) {
            defaults.set(true, forKey: reopenKey)
            return [last]
        }
        return []
    }

    private static func store(_ list: [Data]) {
        defaults.set(list, forKey: recentKey)
        defaults.removeObject(forKey: legacyKey)
    }

    private static func resolve(_ data: Data) -> URL? {
        var stale = false
        return (try? URL(resolvingBookmarkData: data, options: resolutionOptions, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale))
    }
}
