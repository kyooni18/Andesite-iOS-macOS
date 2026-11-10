#if DEBUG && os(macOS)
import AppKit

/// Debug builds only: saves an image of the key window (including the title
/// bar) for checking layout, into `folder` (the open vault's hidden
/// .andesite folder, which tools outside the sandbox can read) or the app's
/// temporary directory.
enum WindowSnapshot {
    @MainActor
    static func capture(into folder: URL?) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible),
              let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        let directory = folder?.appending(path: ".andesite") ?? FileManager.default.temporaryDirectory
        let url = directory.appending(path: "window-snapshot.png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("Saved window snapshot to \(url.path)")
    }

    /// The main window, whether or not it is key or even visible to the user.
    @MainActor
    static func write(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) ?? NSApp.windows.first,
              let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
