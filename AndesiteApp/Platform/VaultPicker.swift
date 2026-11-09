#if os(macOS)
import AppKit

/// The native folder picker for choosing a vault.
enum VaultPicker {
    static func chooseVault() async -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open Vault")
        panel.message = String(localized: "Choose a folder of Markdown notes.")
        panel.prompt = "Open"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        return await panel.begin() == .OK ? panel.url : nil
    }

    /// Shows the picker and opens the chosen folder in `model`.
    static func openVault(in model: VaultModel) {
        Task {
            if let url = await chooseVault() { model.requestOpenVault(url) }
        }
    }
}
#endif
