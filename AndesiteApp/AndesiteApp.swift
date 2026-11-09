import SwiftUI

@main
struct AndesiteApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var model = VaultModel()

    var body: some Scene {
        // One window per app: a vault can be open in only one place at a time.
        Window("Andesite", id: "main") {
            ContentView()
                .environment(model)
                .task {
                    appDelegate.model = model
                    await model.restoreLastVault()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands { AndesiteCommands(model: model) }

        Settings {
            SettingsView()
        }
    }
}
