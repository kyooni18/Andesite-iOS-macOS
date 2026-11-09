import Foundation
import Observation

/// What the sidebar shows for each vault, kept across launches and across
/// switching between Files and Search: the open folders in the tree, and the
/// search text and its case setting.
@Observable @MainActor
final class SidebarMemory {
    /// Folder IDs in the tree ("Projects/", "Projects/Old/").
    var expandedFolders: Set<String> = [] { didSet { save() } }
    var searchQuery = "" { didSet { save() } }
    var searchCaseSensitive = false { didSet { save() } }

    private static let key = "sidebarMemory"
    @ObservationIgnored private var vaultKey: String?
    @ObservationIgnored private var isLoading = false

    private struct Stored: Codable {
        var expandedFolders: [String] = []
        var searchQuery = ""
        var searchCaseSensitive = false
    }

    /// Switches to `vault`'s remembered state (nil: no vault open).
    func load(for vault: String?) {
        isLoading = true
        defer { isLoading = false }
        vaultKey = vault
        let stored = vault.flatMap { Self.all()[$0] } ?? Stored()
        expandedFolders = Set(stored.expandedFolders)
        searchQuery = stored.searchQuery
        searchCaseSensitive = stored.searchCaseSensitive
    }

    /// Forgets open folders that no longer exist.
    func keepFolders(_ existing: Set<String>) {
        let kept = expandedFolders.intersection(existing)
        if kept != expandedFolders { expandedFolders = kept }
    }

    private func save() {
        guard !isLoading, let vaultKey else { return }
        var all = Self.all()
        all[vaultKey] = Stored(expandedFolders: expandedFolders.sorted(), searchQuery: searchQuery,
                               searchCaseSensitive: searchCaseSensitive)
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
    }

    private static func all() -> [String: Stored] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
    }
}
