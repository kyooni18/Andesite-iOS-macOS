import SwiftUI

enum EditorSettings {
    static let fontSizeKey = "editorFontSize"
    static let defaultFontSize: Double = 15
    static let fontNameKey = "editorFontName"
    /// Used when the name is empty or no installed font has it.
    static let defaultFontName = "SF Pro"
}

/// The Settings window (⌘,): General, and Sync for the open vault.
struct SettingsView: View {
    enum Tab: String { case general, sync }
    static let tabKey = "settingsTab"
    @AppStorage(SettingsView.tabKey) private var tab = Tab.general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Tab.general)
            SyncSettings()
                .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
                .tag(Tab.sync)
        }
        .frame(width: 460)
        .appAccent()
    }
}
