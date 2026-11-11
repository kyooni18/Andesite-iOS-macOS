import Foundation

/// The open vault's preferences, kept in the vault folder (like Obsidian's
/// `.obsidian`): `<vault>/.andesite/settings.json`. The views keep reading
/// and writing their `@AppStorage` keys; this loads the vault's values into
/// UserDefaults when it opens and writes them back to the file when they
/// change, so the vault carries its look (accent, fonts, graph, file tree)
/// to wherever it is opened. The backend syncs settings.json while keeping
/// the rest of the hidden folder private to this device.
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
    /// A saved preference change should trigger live sync, just like an edit.
    var onWrite: (() -> Void)?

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
            apply(stored)
            written = stored
        } else {
            written = [:]
            write()
        }
    }

    /// Writes a pending change now (before the vault closes).
    func flush() {
        pendingWrite?.cancel()
        pendingWrite = nil
        // UserDefaults notifications may not have arrived before Sync Now or
        // closing the vault. Compare the values themselves, not just the task.
        if hasLocalChanges { write() }
    }

    /// Applies settings received by sync or a shared-folder provider without
    /// reopening the vault. Keep local preferences still waiting to be saved.
    func reload() {
        guard let fileURL, let stored = Self.read(fileURL),
              !NSDictionary(dictionary: stored).isEqual(to: written) else { return }
        let values = mergingLocalChanges(into: stored)
        written = stored
        apply(values)
        defaultsChanged()
    }

    static func fileURL(in vault: URL) -> URL {
        vault.appending(path: directoryName, directoryHint: .isDirectory).appending(path: filename)
    }

    // MARK: Private

    private func defaultsChanged() {
        guard !isApplying, fileURL != nil, hasLocalChanges else { return }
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

    private var hasLocalChanges: Bool {
        let saved = written.filter { Self.keys.contains($0.key) }
        return !NSDictionary(dictionary: snapshot()).isEqual(to: saved)
    }

    private func mergingLocalChanges(into stored: [String: Any]) -> [String: Any] {
        let local = snapshot()
        var merged = stored
        for key in Self.keys {
            let current = local[key].map { [key: $0] } ?? [:]
            let previous = written[key].map { [key: $0] } ?? [:]
            if !NSDictionary(dictionary: current).isEqual(to: previous) { merged[key] = local[key] }
        }
        return merged
    }

    private func apply(_ values: [String: Any]) {
        isApplying = true
        defer { isApplying = false }
        for key in Self.keys {
            if let value = values[key], PropertyListSerialization.propertyList([value], isValidFor: .binary) {
                defaults.set(value, forKey: key)
            } else { defaults.removeObject(forKey: key) }
        }
    }

    private func write() {
        guard let fileURL else { return }
        // Another device may have changed different keys while our debounce
        // was pending. Preserve those and keys introduced by newer app versions.
        let stored = Self.read(fileURL) ?? written
        let values = mergingLocalChanges(into: stored)
        do {
            if NSDictionary(dictionary: values).isEqual(to: stored), Self.read(fileURL) != nil {
                written = values
                apply(values)
                return
            }
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: fileURL, options: .atomic)
            written = values
            apply(values)
            onWrite?()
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
