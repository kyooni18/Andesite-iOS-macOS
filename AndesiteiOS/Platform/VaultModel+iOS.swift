import Foundation
import AndesiteCore

/// What the iOS app adds to the shared `VaultModel`: catching up with the
/// folder on returning to the app, and bringing files in.
extension VaultModel {
    /// Scans the folder for changes made elsewhere (Files, other apps,
    /// while the app was suspended), then reloads what is shown.
    func refreshFromDisk() async {
        guard let vault else { return }
        _ = try? await vault.refresh()
        await reloadDocuments()
    }

    /// The file behind a vault-relative path.
    func fileURL(_ path: String) -> URL? {
        vaultURL?.appending(path: path)
    }

    var isCloudVault: Bool { openCloudVaultName != nil }

    /// Copies files and folders (from Files or another app) into `folder`
    /// of the open vault, through the backend so they are indexed at once.
    /// Names that are taken are numbered. Returns how many files came in.
    @discardableResult
    func importItems(_ urls: [URL], into folder: String) async -> Int {
        guard let vault else { return 0 }
        var imported = 0
        var taken = Set(files.map { $0.path.lowercased() }).union(documents.map { $0.path.lowercased() })
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            for (file, relative) in Self.files(at: url) {
                let path = Self.available((folder.isEmpty ? "" : folder + "/") + relative, taken: taken)
                taken.insert(path.lowercased())
                do {
                    try await vault.create(path, contentsOf: file)
                    imported += 1
                } catch {
                    errorMessage = "“\(relative)” couldn’t be imported. \(Self.describe(error))"
                }
            }
        }
        await reloadDocuments()
        return imported
    }

    /// The files at `url` (itself, or everything in it) with their paths
    /// relative to its parent. Hidden files are skipped.
    private nonisolated static func files(at url: URL) -> [(URL, String)] {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
        guard values?.isDirectory == true else { return [(url, url.lastPathComponent)] }
        let base = url.lastPathComponent
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                        options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var result: [(URL, String)] = []
        let prefix = url.standardizedFileURL.path(percentEncoded: false)
        while let item = enumerator?.nextObject() as? URL {
            guard (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            var relative = String(item.standardizedFileURL.path(percentEncoded: false).dropFirst(prefix.count))
            while relative.hasPrefix("/") { relative.removeFirst() }
            result.append((item, base + "/" + relative))
        }
        return result
    }

    /// `path`, or "name 2.ext" etc. if a file already has it.
    nonisolated static func available(_ path: String, taken: Set<String>) -> String {
        guard taken.contains(path.lowercased()) else { return path }
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension
        let stem = ext.isEmpty ? path : String(path.dropLast(ext.count + 1))
        var number = 2
        while true {
            let candidate = stem + " \(number)" + (ext.isEmpty ? "" : "." + ext)
            if !taken.contains(candidate.lowercased()) { return candidate }
            number += 1
        }
    }
}
