#if os(macOS)
import AppKit

/// The native folder picker for choosing a vault.
enum VaultPicker {
    static func chooseVault() async -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open Vault"
        panel.message = "Choose a folder of Markdown notes."
        panel.prompt = "Open"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        return await panel.begin() == .OK ? panel.url : nil
    }
}
#endif
