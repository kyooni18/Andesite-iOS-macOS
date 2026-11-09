import Foundation

/// Where vaults downloaded from a sync server keep their files: inside the
/// app's own storage (Application Support/Cloud Vaults/<server>/<vault>),
/// out of the user's way. They are opened from the app, not from Finder.
enum CloudVaults {
    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Cloud Vaults", directoryHint: .isDirectory)
    }

    /// The folder for `vault` on `server` (nil: the server's only vault),
    /// created if needed.
    static func folder(server: URL, vault: String?) throws -> URL {
        let folder = location(server: server, vault: vault)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Where `folder(server:vault:)` is, without creating it.
    static func location(server: URL, vault: String?) -> URL {
        let host = [server.host(percentEncoded: false), server.port.map(String.init)].compactMap { $0 }.joined(separator: " ")
        let name = vault ?? "Andesite"
        return root.appending(path: host.isEmpty ? "Server" : host, directoryHint: .isDirectory)
            .appending(path: name, directoryHint: .isDirectory)
    }

    static func contains(_ url: URL) -> Bool {
        url.standardizedFileURL.path(percentEncoded: false).hasPrefix(root.standardizedFileURL.path(percentEncoded: false))
    }
}
