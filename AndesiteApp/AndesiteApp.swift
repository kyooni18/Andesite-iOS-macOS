import SwiftUI

@main
struct AndesiteApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    #if DEBUG
    @State private var model = VaultModel(remembersVault: !DebugSnapshotMode.isActive)
    #else
    @State private var model = VaultModel()
    #endif

    var body: some Scene {
        // One window per app: a vault can be open in only one place at a time.
        Window("Andesite", id: "main") {
            ContentView()
                .environment(model)
                .appAccent()
                .task {
                    appDelegate.model = model
                    #if DEBUG
                    if DebugSnapshotMode.isActive { return await DebugSnapshotMode.run(model) }
                    #endif
                    await model.restoreLastVault()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands { AndesiteCommands(model: model) }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
