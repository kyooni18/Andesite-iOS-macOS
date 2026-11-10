#if os(macOS)
import AppKit

/// Saves pending edits before the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: VaultModel?

    #if DEBUG
    func applicationWillFinishLaunching(_ notification: Notification) {
        if DebugSnapshotMode.isActive { DebugSnapshotMode.hideApp() }
    }
    #endif

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        Task {
            _ = await model.saveAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#endif
