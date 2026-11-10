#if DEBUG && os(macOS)
import AppKit
import AndesiteCore

/// Debug builds only: a way to look at the Mac window without showing it.
/// Run the built binary with `-debug.snapshot <png path>`; the app takes no
/// Dock icon, keeps its window transparent and out of the way of the mouse,
/// saves a picture of it and quits. It neither restores nor remembers the
/// user's vault. What the picture shows:
///
///     -debug.vault <folder>        the vault to open (none: the empty window)
///     -debug.open <note name>      a note to open; repeat names with "|" for tabs
///     -debug.graph YES             a graph tab
///     -debug.tag <tag>             the sidebar's list of notes with a tag
///     -debug.sidebarMode <mode>    files, search or bookmarks
///     -debug.search <text>         the sidebar's search (with sidebarMode search)
///     -debug.dark YES              dark mode (`-debug.light YES`: light)
///     -debug.wait <seconds>        how long to let the window settle (3)
///
/// `@AppStorage` values can be set the same way (`-inspectorVisible NO`);
/// launch arguments are not saved, and the mode writes no preferences of
/// its own.
///
/// The built app is sandboxed: it can't read a vault or write a picture
/// outside its container. Run a copy re-signed without entitlements
/// (`codesign --force --deep --sign -`). That copy reads the preferences
/// of any other unsandboxed build (~/Library/Preferences), so leave the
/// window's size alone: a resize would be remembered there.
enum DebugSnapshotMode {
    static var output: String? { UserDefaults.standard.string(forKey: "debug.snapshot") }
    static var isActive: Bool { output != nil }

    /// Before the window exists: no Dock icon, no activation, and every
    /// window invisible from its first frame.
    @MainActor
    static func hideApp() {
        NSApp.setActivationPolicy(.accessory)
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                for window in NSApp.windows where window.alphaValue != 0 {
                    window.alphaValue = 0
                    window.ignoresMouseEvents = true
                    window.orderBack(nil)
                }
            }
        }
    }

    @MainActor
    static func run(_ model: VaultModel) async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "debug.dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if defaults.bool(forKey: "debug.light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if let path = defaults.string(forKey: "debug.vault") {
            model.requestOpenVault(URL(fileURLWithPath: path, isDirectory: true))
            for _ in 0..<100 where model.documents.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        }
        for name in (defaults.string(forKey: "debug.open") ?? "").split(separator: "|") {
            guard let document = model.documents.first(where: { $0.displayTitle == name }) else { continue }
            model.open(document.id, inNewTab: model.openDocument != nil)
            try? await Task.sleep(for: .milliseconds(300))
        }
        if defaults.bool(forKey: "debug.graph") { model.openGraph() }
        if let tag = defaults.string(forKey: "debug.tag") { model.tagFilter = tag }
        if let query = defaults.string(forKey: "debug.search") { model.sidebar.searchQuery = query }
        let wait = defaults.double(forKey: "debug.wait")
        try? await Task.sleep(for: .seconds(wait > 0 ? wait : 3))
        print("debug.snapshot: \(model.documents.count) notes, \(model.tabs.count) tabs, error: \(model.errorMessage ?? "none")")
        if let output { WindowSnapshot.write(to: URL(fileURLWithPath: output)) }
        exit(0)
    }
}
#endif
