import Foundation
import AndesiteCore

/// Renaming and deleting notes and folders from the sidebar.
extension VaultModel {
    /// The vault-relative path of what the sidebar has selected: a clicked
    /// folder, else the open note.
    var selectedPath: String? { selectedFolder ?? openDocument?.path }

    /// Renames a note or folder in place: `name` is the new last component
    /// (a note's ".md" is kept).
    func rename(_ path: String, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard !name.contains("/"), !name.contains(":"), !name.hasPrefix(".") else {
            errorMessage = "A name can’t contain “/” or “:”, or start with “.”."
            return
        }
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        let isNote = documents.contains { $0.path == path }
        let target = (parent.isEmpty ? "" : parent + "/") + name + (isNote && !name.lowercased().hasSuffix(".md") ? ".md" : "")
        guard target != path else { return }
        await move(path, to: target)
    }

    /// Deletes a note, another file, or a folder with everything in it.
    /// Tabs showing a deleted note close. Notes stay in the vault's history,
    /// so they can be restored.
    func delete(_ path: String) async {
        guard let vault else { return }
        let prefix = path + "/"
        let paths = files.map(\.path).filter { $0 == path || $0.hasPrefix(prefix) }
        let isFolder = !files.contains { $0.path == path }
        do {
            for file in paths {
                let current = try await vault.document(file)
                for tab in tabs where tab.document?.id == current.id { closeTab(tab.id) }
                try await vault.delete(file, revision: current.revisionID)
            }
            if isFolder, let root = vaultURL {
                // Folders left empty (only folders, no files, remain).
                try? removeEmptyFolders(root.appending(path: path))
                emptyFolders = emptyFolders.filter { $0 != path && !$0.hasPrefix(prefix) }
                if selectedFolder == path || selectedFolder?.hasPrefix(prefix) == true { selectedFolder = nil }
            }
        } catch {
            errorMessage = "“\(path)” couldn’t be deleted. \(Self.describe(error))"
        }
        await reloadDocuments()
    }

    /// Removes `folder` if it holds nothing but (empty) folders.
    private func removeEmptyFolders(_ folder: URL) throws {
        let manager = FileManager.default
        for item in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) {
            guard (try item.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else { continue }
            try removeEmptyFolders(item)
        }
        let left = try manager.contentsOfDirectory(atPath: folder.path).filter { $0 != ".DS_Store" }
        if left.isEmpty { try manager.removeItem(at: folder) }
    }
}
