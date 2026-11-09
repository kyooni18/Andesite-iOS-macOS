#if os(macOS)
import AppKit

/// Saves pending edits before the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: VaultModel?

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
