import Foundation
import Observation
import UIKit
import AndesiteCore
/// The local vaults: every folder directly in the app's Documents folder,
/// which the Files app shows as On My iPhone (iPad) › Andesite. The folders
/// are the vaults themselves, not copies; Andesite's own state (catalog,
/// stored versions) is kept in Library/Application Support, out of Files.
@MainActor @Observable
final class VaultLibrary {
    struct LocalVault: Identifiable, Hashable {
        let url: URL
        var name: String { url.lastPathComponent }
        var id: String { name }
    }

    /// The Documents folder (overridable for tests).
    let root: URL
    private(set) var localVaults: [LocalVault] = []

    init(root: URL = URL.documentsDirectory) {
        self.root = root
        reload()
    }

    /// Lists the vault folders again (they may change in Files).
    func reload() {
        let manager = FileManager.default
        let items = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles])) ?? []
        localVaults = items
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            // iOS puts files other apps send ("Copy to Andesite") in Inbox.
            .filter { $0.lastPathComponent != "Inbox" }
            .map { LocalVault(url: $0.standardizedFileURL) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func vault(named name: String) -> LocalVault? {
        localVaults.first { $0.name == name }
    }

    /// Makes a new, empty vault folder.
    @discardableResult
    func create(named name: String, welcome: Bool = false) throws -> URL {
        let name = try Self.validated(name)
        let url = root.appending(path: name, directoryHint: .isDirectory)
        guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw LibraryError.exists(name)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        if welcome {
            try Data(Self.welcomeNote.utf8).write(to: url.appending(path: "Welcome.md"))
        }
        reload()
        return url
    }

    /// The first time the app runs, one vault to start in.
    func createStarterVaultIfNeeded() {
        let key = "createdStarterVault"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if localVaults.isEmpty { _ = try? create(named: "Personal", welcome: true) }
    }

    /// Renames a (closed) vault folder. Its history follows it: state is
    /// kept by the folder's identity, not its name.
    @discardableResult
    func rename(_ vault: LocalVault, to name: String) throws -> URL {
        let name = try Self.validated(name)
        guard name != vault.name else { return vault.url }
        let destination = root.appending(path: name, directoryHint: .isDirectory)
        guard !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) else {
            throw LibraryError.exists(name)
        }
        try FileManager.default.moveItem(at: vault.url, to: destination)
        reload()
        return destination
    }

    /// Deletes a (closed) vault folder and Andesite's state for it.
    func delete(_ vault: LocalVault) throws {
        Self.removeState(of: vault.url)
        try FileManager.default.removeItem(at: vault.url)
        reload()
    }

    /// Copies a folder of Markdown (from Files, another app or a provider)
    /// in as a new vault, named after it (numbered when taken).
    @discardableResult
    func importFolder(_ source: URL) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var name = (try? Self.validated(source.lastPathComponent)) ?? "Imported"
        var number = 2
        let base = name
        while FileManager.default.fileExists(atPath: root.appending(path: name).path(percentEncoded: false)) {
            name = "\(base) \(number)"
            number += 1
        }
        let destination = root.appending(path: name, directoryHint: .isDirectory)
        var coordinationError: NSError?
        var copyError: Error?
        // Coordinated, so a file provider can materialise the folder first.
        NSFileCoordinator().coordinate(readingItemAt: source, options: [.withoutChanges], error: &coordinationError) { url in
            do { try FileManager.default.copyItem(at: url, to: destination) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
        // A copied vault's marker names the old place; it starts afresh here.
        try? FileManager.default.removeItem(at: destination.appending(path: VaultPathRegistry.directoryName))
        reload()
        return destination
    }

    /// Removes the catalog and stored versions kept for the vault at `url`.
    static func removeState(of url: URL) {
        let path = VaultPath.canonical(url)
        guard let state = try? Vault.plannedStateDirectory(vaultDirectory: path) else { return }
        try? FileManager.default.removeItem(atPath: state)
    }

    static func validated(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":"), !trimmed.hasPrefix("."),
              trimmed != "Inbox" else { throw LibraryError.invalidName }
        return trimmed
    }

    enum LibraryError: LocalizedError {
        case invalidName
        case exists(String)

        var errorDescription: String? {
            switch self {
            case .invalidName: "A vault name can’t be empty, contain “/” or “:”, or start with “.”."
            case .exists(let name): String(localized: "There is already a vault named “\(name)”.")
            }
        }
    }

    static var welcomeNote: String {
        let location = UIDevice.current.userInterfaceIdiom == .pad ? "On My iPad" : "On My iPhone"
        return """
    ---
    tags: [welcome]
    ---
    # Welcome to Andesite

    This vault is a folder in **Files › \(location) › Andesite**. Every note is a plain Markdown file you can open with other apps too.
    - [ ] Write your first note
    - [ ] Link notes with [[wiki links]]
    - [ ] Tag them with #ideas

    ## Tips
    - Tap a [[wiki link]] to open it, or create the note it names.
    - The toolbar above the keyboard formats the selection.
    - The inspector shows the outline, links, properties and tags.

    """
    }
}
