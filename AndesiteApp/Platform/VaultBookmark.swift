import Foundation

/// Remembers the most recently opened vault across launches with a
/// security-scoped bookmark, as the App Sandbox requires.
enum VaultBookmark {
    private static let key = "lastVaultBookmark"

    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif

    static func remember(_ url: URL) {
        guard let data = try? url.bookmarkData(options: creationOptions) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// The remembered vault, or nil if there is none or it no longer resolves.
    static func restore() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolutionOptions,
                                 bookmarkDataIsStale: &stale) else {
            forget()
            return nil
        }
        return url
    }
}
