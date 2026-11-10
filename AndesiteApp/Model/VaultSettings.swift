import Foundation

/// The open vault's preferences, kept in the vault folder (like Obsidian's
/// `.obsidian`): `<vault>/.andesite/settings.json`. The views keep reading
/// and writing their `@AppStorage` keys; this loads the vault's values into
/// UserDefaults when it opens and writes them back to the file when they
/// change, so the vault carries its look (accent, fonts, graph, file tree)
/// to wherever it is opened. Hidden folders are neither indexed nor synced.
@MainActor
final class VaultSettings {
    static let directoryName = ".andesite"
    static let filename = "settings.json"

    /// The preferences that belong to a vault. Window sizes, the server
    /// account and the like stay with the device.
    static let keys: [String] = [
        // Appearance and editor
        "accentColor", "accentCustomColor", "ios.appearance",
        "editorFontName", "editorCodeFontName", "editorFontSize",
        // File tree and search
        "treeSort", "treeReversed", "treeFoldersFirst", "treeShowsOtherFiles", "searchSort",
        // Graph
        "graph.showTags", "graph.showAttachments", "graph.showUnresolved", "graph.showIsolated",
        "graph.nodeSize", "graph.linkDistance", "graph.repulsion", "graph.centerForce",
        "graph.localDepth", "graph.panelOpen",
        // Inspector
        "inspector.pane",
    ]

    private let defaults: UserDefaults
    private var fileURL: URL?
    private var written: [String: Any] = [:]
    private var isApplying = false
    private var pendingWrite: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.defaultsChanged() }
        }
    }

    /// Switches to `vault`'s preferences (nil: no vault open; the last
    /// vault's stay in effect). A vault without a settings file takes the
    /// current ones, and gets a file holding them.
    func attach(to vault: URL?) {
        flush()
        fileURL = vault.map { Self.fileURL(in: $0) }
        guard let fileURL else { written = [:]; return }
        if let stored = Self.read(fileURL) {
            isApplying = true
            for key in Self.keys {
                if let value = stored[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            isApplying = false
            written = stored
        } else {
            written = [:]
            write()
        }
    }

    /// Writes a pending change now (before the vault closes).
    func flush() {
        guard pendingWrite != nil else { return }
        pendingWrite?.cancel()
        pendingWrite = nil
        write()
    }

    static func fileURL(in vault: URL) -> URL {
        vault.appending(path: directoryName, directoryHint: .isDirectory).appending(path: filename)
    }

    // MARK: Private

    private func defaultsChanged() {
        guard !isApplying, fileURL != nil, !NSDictionary(dictionary: snapshot()).isEqual(to: written) else { return }
        pendingWrite?.cancel()
        // Sliders and steppers change many times a second: write once they settle.
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.pendingWrite = nil
            self.write()
        }
    }

    private func snapshot() -> [String: Any] {
        var values: [String: Any] = [:]
        for key in Self.keys {
            if let value = defaults.object(forKey: key), JSONSerialization.isValidJSONObject([value]) {
                values[key] = value
            }
        }
        return values
    }

    private func write() {
        guard let fileURL else { return }
        let values = snapshot()
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: fileURL, options: .atomic)
            written = values
        } catch {
            // A read-only vault keeps working; its preferences just stay with the device.
        }
    }

    private static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }
}
