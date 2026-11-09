import SwiftUI
import AndesiteCore

@main
struct AndesiteiOSApp: App {
    @State private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(state)
                .environment(state.model)
                .environment(state.graph)
                .environment(state.inspector)
                .appAccent()
                .appAppearance()
                .task {
                    // Tests host the app: they open vaults of their own.
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                    await state.restore()
                }
                .onOpenURL { url in Task { await state.openExternal(url) } }
        }
        .onChange(of: scenePhase) { old, phase in
            switch phase {
            case .background: Task { await state.didEnterBackground() }
            case .active where old != .active: Task { await state.didBecomeActive() }
            default: break
            }
        }
        .backgroundTask(.appRefresh(AppState.backgroundSyncIdentifier)) {
            await state.backgroundSync()
        }
        .commands { AndesiteiOSCommands(state: state) }
    }
}

extension AppState {
    /// A Markdown file opened from Files or shared from another app: a note
    /// in one of the local vaults opens there; anything else is copied into
    /// the open vault (or the first one).
    func openExternal(_ url: URL) async {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
        for vault in library.localVaults {
            let root = vault.url.resolvingSymlinksInPath().path(percentEncoded: false)
            let prefix = root.hasSuffix("/") ? root : root + "/"
            guard path.hasPrefix(prefix) else { continue }
            await open(.local(vault.name))
            let relative = String(path.dropFirst(prefix.count))
            await model.refreshFromDisk()
            if let document = model.documents.first(where: { $0.path == relative }) { openDocument(document.id) }
            return
        }
        if model.vaultURL == nil, let first = library.localVaults.first { await open(.local(first.name)) }
        guard model.vaultURL != nil else { return }
        await model.importItems([url], into: "")
        let name = url.lastPathComponent
        if let document = model.documents.first(where: { $0.path == name || $0.path.hasPrefix(name.dropLast(3) + " ") }) {
            openDocument(document.id)
        }
    }
}
