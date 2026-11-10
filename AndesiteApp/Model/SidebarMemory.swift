import Foundation
import Observation

/// What the sidebar shows for each vault, kept across launches and across
/// switching between Files and Search: the open folders in the tree, and the
/// search text and its case setting. Kept in the vault folder,
/// `<vault>/.andesite/workspace.json`, beside its settings.
@Observable @MainActor
final class SidebarMemory {
    /// Folder IDs in the tree ("Projects/", "Projects/Old/").
    var expandedFolders: Set<String> = [] { didSet { save() } }
    var searchQuery = "" { didSet { save() } }
    var searchCaseSensitive = false { didSet { save() } }

    static let filename = "workspace.json"
    /// Where each vault's state was kept before it moved into the vault.
    private static let legacyKey = "sidebarMemory"
    @ObservationIgnored private var fileURL: URL?
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?

    private struct Stored: Codable {
        var expandedFolders: [String] = []
        var searchQuery = ""
        var searchCaseSensitive = false
    }

    /// Switches to the remembered state of the vault at `vault` (nil: no
    /// vault open); `legacyPath` finds what an older version kept.
    func load(for vault: URL?, legacyPath: String? = nil) {
        flush()
        isLoading = true
        defer { isLoading = false }
        fileURL = vault.map {
            $0.appending(path: VaultSettings.directoryName, directoryHint: .isDirectory).appending(path: Self.filename)
        }
        let stored = fileURL.flatMap(Self.read) ?? legacyPath.flatMap { Self.legacy()[$0] } ?? Stored()
        expandedFolders = Set(stored.expandedFolders)
        searchQuery = stored.searchQuery
        searchCaseSensitive = stored.searchCaseSensitive
    }

    /// Forgets open folders that no longer exist.
    func keepFolders(_ existing: Set<String>) {
        let kept = expandedFolders.intersection(existing)
        if kept != expandedFolders { expandedFolders = kept }
    }

    /// Writes a pending change now (before the vault closes).
    func flush() {
        guard pendingWrite != nil else { return }
        pendingWrite?.cancel()
        pendingWrite = nil
        write()
    }

    private func save() {
        guard !isLoading, fileURL != nil else { return }
        pendingWrite?.cancel()
        // Typing a search changes it per keystroke: write once it settles.
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.pendingWrite = nil
            self.write()
        }
    }

    private func write() {
        guard let fileURL else { return }
        let stored = Stored(expandedFolders: expandedFolders.sorted(), searchQuery: searchQuery,
                            searchCaseSensitive: searchCaseSensitive)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(stored) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func read(_ url: URL) -> Stored? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private static func legacy() -> [String: Stored] {
        guard let data = UserDefaults.standard.data(forKey: legacyKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
    }
}
