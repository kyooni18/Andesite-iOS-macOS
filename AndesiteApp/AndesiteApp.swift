import SwiftUI

@main
struct AndesiteApp: App {
    @State private var model = VaultModel()

    var body: some Scene {
        // One window per app: a vault can be open in only one place at a time.
        Window("Andesite", id: "main") {
            ContentView()
                .environment(model)
                .task { await model.restoreLastVault() }
        }
        .commands { AndesiteCommands(model: model) }
    }
}
