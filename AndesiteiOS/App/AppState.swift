import Foundation
import Observation
import UIKit
import BackgroundTasks
import AndesiteCore

/// Which vault is open, as the user chose it: a folder in Documents, or a
/// vault on the Andesite server (kept in Application Support and synced).
enum VaultRef: Codable, Hashable {
    case local(String)
    case cloud(String)

    var name: String {
        switch self {
        case .local(let name), .cloud(let name): name
        }
    }

    var isCloud: Bool { if case .cloud = self { true } else { false } }
}

/// The iPhone/iPad app around the shared `VaultModel`: opening vaults,
/// navigation, recents, and what happens as the app moves between the
/// foreground and the background.
@MainActor @Observable
final class AppState {
    let model: VaultModel
    let library: VaultLibrary
    let graph = GraphStore()
    let inspector = InspectorModel()
    let recents = RecentDocuments()

    private(set) var openVault: VaultRef?
    /// The left sidebar: a drawer over the note on narrow screens, a
    /// column beside it on wide ones (`isSidebarPersistent`).
    var showsSidebar = false
    var isSidebarPersistent = false
    /// All tabs as cards, in place of the open one.
    var showsTabOverview = false
    /// The vault list over the open vault, to switch or manage vaults.
    var showsVaultManager = false
    var showsSettings = false
    /// Remembered, so the iPad's right-hand column stays as it was left.
    var showsInspector = UserDefaults.standard.bool(forKey: "ios.showsInspector") {
        didSet { UserDefaults.standard.set(showsInspector, forKey: "ios.showsInspector") }
    }
    /// Notes tagged with this, after a tag is tapped.
    var tagSheet: String?
    /// A note or folder (vault-relative) the user is choosing a new folder for.
    var movingPath: String?

    @ObservationIgnored private var presenter: VaultFolderPresenter?
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var refreshSoon: Task<Void, Never>?

    static let backgroundSyncIdentifier = "kyooni18.Andesite.sync"
    private static let lastVaultKey = "ios.lastVault"

    init(model: VaultModel = VaultModel(remembersVault: false), library: VaultLibrary = VaultLibrary()) {
        self.model = model
        self.library = library
    }

    // MARK: Vaults

    /// Opens a vault and shows its files. Unsaved edits in the vault being
    /// left are saved first; if they can't be, the user is asked.
    func open(_ ref: VaultRef) async {
        showsVaultManager = false
        if openVault == ref, model.vaultURL != nil { return }
        if model.vaultURL != nil {
            guard await model.closeAndWait() else {
                model.errorMessage = String(localized: "The open notes couldn’t be saved, so the vault was left open.")
                return
            }
        }
        stopPresenting()
        graph.reset()
        openVault = ref
        switch ref {
        case .local(let name):
            guard let vault = library.vault(named: name) else {
                openVault = nil
                model.errorMessage = "“\(name)” isn’t in Andesite’s folder any more."
                return
            }
            model.requestOpenVault(vault.url)
        case .cloud(let name):
            model.openCloudVault(name)
        }
        showsTabOverview = false
        await waitForOpening()
        guard model.vaultURL != nil else {
            openVault = nil
            UserDefaults.standard.removeObject(forKey: Self.lastVaultKey)
            return
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(ref), forKey: Self.lastVaultKey)
        if case .local = ref, let url = model.vaultURL { startPresenting(url) }
    }

    /// Closes the vault and goes back to the vault list.
    func closeVault() async {
        guard await model.closeAndWait() else { return }
        stopPresenting()
        graph.reset()
        openVault = nil
        showsTabOverview = false
        UserDefaults.standard.removeObject(forKey: Self.lastVaultKey)
    }

    /// Reopens the vault that was open when the app last ran.
    func restore() async {
        library.createStarterVaultIfNeeded()
        guard openVault == nil, let data = UserDefaults.standard.data(forKey: Self.lastVaultKey),
              let ref = try? JSONDecoder().decode(VaultRef.self, from: data) else { return }
        if case .cloud = ref, !model.cloud.isConnected { return }
        await open(ref)
        #if DEBUG
        // Screenshots: `-debug.showsSidebar YES`, `-debug.showsTabOverview YES`,
        // `-debug.tabPerNote YES`, `-debug.showsSettings YES`, `-debug.showsVaultManager YES`,
        // `-debug.showsGraph YES`; `-ios.showsInspector YES` opens the inspector.
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "debug.showsSidebar") { showsSidebar = true }
        if defaults.bool(forKey: "debug.tabPerNote") {
            for _ in 0..<60 where model.documents.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            for document in model.documents { model.open(document.id, inNewTab: true) }
            if model.tabs.first?.document == nil, model.tabs.count > 1, let empty = model.tabs.first { model.closeTab(empty.id) }
        }
        if defaults.bool(forKey: "debug.showsTabOverview") { showsTabOverview = true }
        if defaults.bool(forKey: "debug.showsSettings") { showsSettings = true }
        if defaults.bool(forKey: "debug.showsVaultManager") { showsVaultManager = true }
        if defaults.bool(forKey: "debug.showsGraph") { showGraph() }
        #endif
    }

    /// Waits until the vault the model is opening is open (or failed).
    private func waitForOpening() async {
        // `requestOpenVault` saves first, then opens, on its own task.
        for _ in 0..<600 {
            try? await Task.sleep(for: .milliseconds(25))
            if !model.isOpening, model.vaultURL != nil || model.errorMessage != nil { break }
        }
    }

    /// Before renaming or deleting a vault folder.
    func closeIfOpen(_ ref: VaultRef) async -> Bool {
        guard openVault == ref else { return true }
        guard await model.closeAndWait() else { return false }
        stopPresenting()
        graph.reset()
        openVault = nil
        showsTabOverview = false
        UserDefaults.standard.removeObject(forKey: Self.lastVaultKey)
        return true
    }

    /// Removes the app's copy of a server vault (the server keeps it).
    func removeLocalCopy(ofCloudVault name: String) async {
        guard await closeIfOpen(.cloud(name)), let folder = try? model.cloud.folder(for: name) else { return }
        VaultLibrary.removeState(of: folder)
        let path = VaultPath.canonical(folder)
        SyncConfiguration.save(nil, for: path)
        SyncCredentials.removeToken(for: path)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Whether the server vault `name` has been downloaded to this device.
    func hasLocalCopy(ofCloudVault name: String) -> Bool {
        guard let server = model.cloud.server, let url = URL(string: server) else { return false }
        let folder = CloudVaults.location(server: url, vault: name)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return !contents.filter { !$0.hasPrefix(".") }.isEmpty
    }

    // MARK: Documents

    /// Opens a note and shows it.
    func openDocument(_ id: Data, line: Int? = nil, inNewTab: Bool = false) {
        if let line { model.open(id, line: line, inNewTab: inNewTab) } else { model.open(id, inNewTab: inNewTab) }
        showEditor()
    }

    /// Brings the open tab forward: the drawer and the tab cards step aside.
    func showEditor() {
        showsTabOverview = false
        if !isSidebarPersistent { showsSidebar = false }
    }

    /// The vault's graph, in a tab of its own (as on the Mac).
    func showGraph() {
        model.openGraph()
        showEditor()
    }

    /// The open note's neighbourhood, in a tab of its own.
    func showLocalGraph(_ id: Data) {
        if model.openDocument?.id != id { model.open(id) }
        model.openGraph(local: true)
        showEditor()
    }

    // MARK: Tabs

    /// The next (or previous) tab, wrapping around.
    func cycleTab(by step: Int) {
        let tabs = model.tabs
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == model.activeTabID }) else { return }
        model.activateTab(tabs[(index + step + tabs.count) % tabs.count].id)
    }

    /// An empty tab, shown at once.
    func newTab() {
        model.newTab()
        showEditor()
    }

    /// Follows a graph node: a note opens; a tag lists its notes; an
    /// attachment is previewed; a missing note is created.
    func openGraphNode(_ node: GraphData.Node) {
        switch node.kind {
        case .note: openDocument(node.id)
        case .attachment: model.openInDefaultApp(node.path)
        case .tag: tagSheet = node.path
        case .unresolved:
            Task {
                await model.openWikiLink(node.path)
                showEditor()
            }
        }
    }

    func noteOpened() {
        guard let id = model.openDocument?.id, let vault = openVault else { return }
        recents.add(id, in: vault)
    }

    // MARK: Lifecycle

    /// Leaving the foreground: save, sync once if there's time, then stop
    /// syncing. iOS may suspend the app at any point after this.
    func didEnterBackground() async {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Save and sync")
        _ = await model.saveAll()
        if model.sync.isConfigured { await model.sync.syncAndWait(timeout: .seconds(20)) }
        model.sync.suspend()
        isSuspended = true
        scheduleBackgroundSync()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    /// Back in front: catch up with Files and other apps, sync, and update
    /// the lists, the inspector and the graph (they follow the index).
    func didBecomeActive() async {
        library.reload()
        if openVault != nil {
            await model.refreshFromDisk()
            if isSuspended { model.sync.resume() }
        }
        isSuspended = false
        await model.cloud.refresh()
    }

    /// Background app refresh: a sync of the open server vault, if iOS
    /// grants the time. Best effort; nothing depends on it.
    func backgroundSync() async {
        scheduleBackgroundSync()
        guard model.vaultURL != nil, model.sync.isConfigured else { return }
        _ = await model.saveAll()
        await model.sync.syncAndWait(timeout: .seconds(20))
    }

    private func scheduleBackgroundSync() {
        guard openVault?.isCloud == true || model.sync.isConfigured else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundSyncIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Watching the folder

    private func startPresenting(_ url: URL) {
        stopPresenting()
        presenter = VaultFolderPresenter(url: url) { [weak self] in
            Task { @MainActor in self?.folderChanged() }
        }
    }

    private func stopPresenting() {
        presenter?.stop()
        presenter = nil
        refreshSoon?.cancel()
    }

    /// Another app changed the folder: rescan once the changes settle.
    private func folderChanged() {
        refreshSoon?.cancel()
        refreshSoon = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.refreshFromDisk()
        }
    }
}

/// Recently opened notes, per vault, by document ID (which survives renames).
@MainActor @Observable
final class RecentDocuments {
    private static let key = "ios.recentDocuments"
    private static let limit = 12
    private(set) var stored: [String: [Data]]

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        stored = data.flatMap { try? JSONDecoder().decode([String: [Data]].self, from: $0) } ?? [:]
    }

    func ids(in vault: VaultRef) -> [Data] { stored[Self.key(vault)] ?? [] }

    func add(_ id: Data, in vault: VaultRef) {
        var list = ids(in: vault).filter { $0 != id }
        list.insert(id, at: 0)
        stored[Self.key(vault)] = Array(list.prefix(Self.limit))
        UserDefaults.standard.set(try? JSONEncoder().encode(stored), forKey: Self.key)
    }

    private static func key(_ vault: VaultRef) -> String {
        (vault.isCloud ? "cloud:" : "local:") + vault.name
    }
}
