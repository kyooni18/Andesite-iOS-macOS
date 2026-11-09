import Foundation
import AndesiteCore

/// Composed Unicode (NFC) for file and folder names. Some apps save names
/// decomposed (NFD: Korean as separate jamo, "é" as "e" + accent), which can
/// look broken on other systems and makes equal names compare unequal.
extension VaultModel {
    nonisolated static let normalizesNamesKey = "normalizesNamesToNFC"

    /// Whether names the app creates or renames are saved as NFC (default on).
    nonisolated static var normalizesNames: Bool {
        UserDefaults.standard.object(forKey: normalizesNamesKey) as? Bool ?? true
    }

    nonisolated static func normalizedName(_ name: String) -> String {
        normalizesNames ? name.precomposedStringWithCanonicalMapping : name
    }

    /// Files and folders in the vault whose names aren't NFC.
    var decomposedNameCount: Int {
        let paths = files.map(\.path) + Array(emptyFolders)
        var names = Set<String>()
        for path in paths {
            var prefix = ""
            for part in path.split(separator: "/").map(String.init) {
                prefix += (prefix.isEmpty ? "" : "/") + part
                if part != part.precomposedStringWithCanonicalMapping { names.insert(prefix) }
            }
        }
        return names.count
    }

    /// Renames every file and folder whose name isn't NFC to its NFC form,
    /// folders first (deepest first), through the vault so links and history
    /// follow. Returns how many names are still not NFC afterwards.
    @discardableResult
    func normalizeNamesInVault() async -> Int {
        guard let vault else { return 0 }
        _ = await saveAll()
        func isNFC(_ s: String) -> Bool { s == s.precomposedStringWithCanonicalMapping }
        // Folders: every folder path with a decomposed component, deepest first.
        var folders = Set<String>()
        for path in files.map(\.path) + Array(emptyFolders) {
            let parts = path.split(separator: "/").map(String.init)
            let folderParts = files.contains { $0.path == path } ? Array(parts.dropLast()) : parts
            for depth in folderParts.indices where !isNFC(folderParts[depth]) {
                folders.insert(folderParts[...depth].joined(separator: "/"))
            }
        }
        for folder in folders.sorted(by: { $0.split(separator: "/").count > $1.split(separator: "/").count }) {
            let parent = folder.split(separator: "/").dropLast().joined(separator: "/")
            let name = String(folder.split(separator: "/").last!).precomposedStringWithCanonicalMapping
            // The rename lands even when the vault reports it as a conflict
            // (it sees the two spellings as one path); the rescan below settles it.
            try? await vault.moveDirectory(folder, to: (parent.isEmpty ? "" : parent + "/") + name)
        }
        _ = try? await vault.refresh()
        await reloadDocuments()
        // Then files, now under NFC folders.
        for file in files where !isNFC(file.path.split(separator: "/").last.map(String.init) ?? "") {
            guard let current = try? await vault.document(file.path) else { continue }
            try? await vault.move(file.path, to: file.path.precomposedStringWithCanonicalMapping, revision: current.revisionID)
        }
        _ = try? await vault.refresh()
        await reloadDocuments()
        return decomposedNameCount
    }
}
