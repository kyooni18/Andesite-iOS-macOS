import Foundation
#if canImport(AppKit)
import AppKit
#endif
import Observation
import AndesiteCore
import AndesiteMarkdownUI

/// App state for one open vault: the document list, the tabs and their
/// unsaved edits. All backend calls run off the main actor; results are
/// applied only if they still belong to the current vault session.
@MainActor @Observable
final class VaultModel {
    enum IndexState { case none, indexing, ready }

    /// Something the user asked for that would discard unsaved edits.
    enum PendingAction: Equatable {
        case closeTab(UUID)
        case replace(tab: UUID, with: Data)
        /// Back (-1) or forward (+1) in a tab's history.
        case travel(tab: UUID, step: Int)
        case openVault(URL)
        case closeVault
    }

    private(set) var vaultURL: URL?
    private(set) var documents: [IndexedDocument] = []
    /// Every file, notes and others, with dates (for sorting the tree).
    private(set) var files: [VaultFile] = [] { didSet { attachments = Self.attachments(in: files) } }
    /// Each file's dates on disk, by path. The backend's dates are when it
    /// recorded a revision, so a freshly indexed vault has every file at the
    /// same moment; the tree sorts by these instead.
    private(set) var diskDates: [String: FileDates] = [:]
    /// The files `![[embeds]]` can show, and a fingerprint of them.
    @ObservationIgnored private var attachments: (paths: [String], fingerprint: Int) = ([], 0)
    /// Folders created in this session that hold no documents yet (the
    /// backend lists documents, not folders).
    var emptyFolders: Set<String> = []
    private(set) var indexState: IndexState = .none
    private(set) var isOpening = false
    /// Never empty: with nothing else open there is one empty "New Tab".
    private(set) var tabs: [EditorTab]
    private(set) var activeTabID: UUID?
    /// Previously opened vaults, most recent first (remembered in UserDefaults).
    private(set) var recentVaults: [URL] = []
    /// The server whose vaults are listed and opened from the app.
    let cloud = CloudAccount()
    /// The sidebar's open folders and search, per vault.
    let sidebar = SidebarMemory()
    /// The open vault's preferences, kept in its `.andesite` folder.
    let settings = VaultSettings()
    /// The open vault's bookmarks (Obsidian's `bookmarks.json`).
    let bookmarks = BookmarksModel()
    /// The folder selected in the sidebar (vault-relative, no trailing
    /// slash). Selecting one opens nothing; new items go into it.
    var selectedFolder: String?
    /// The tree row being renamed inline (a vault-relative path).
    var renamingPath: String?
    /// A note, file or folder waiting for the user to confirm its deletion.
    var deletionRequest: String?
    /// A document or folder being named inline in the sidebar.
    var newItemDraft: NewItemDraft?
    /// Waiting for Save / Don't Save / Cancel.
    var pendingAction: PendingAction?
    var errorMessage: String?
    /// Counts reloads of the document list, which follow every change to
    /// the index: saves, moves, outside edits and synced changes. Views
    /// showing indexed data (backlinks, the graph) refresh when it changes.
    private(set) var indexGeneration = 0
    /// A line to scroll the editor to once it shows the document.
    var revealRequest: RevealRequest?

    /// Each tab's editor scroll offset, per document ("tab/document"), so
    /// switching tabs or navigating back returns to where the reader was.
    @ObservationIgnored var scrollOffsets: [String: CGFloat] = [:]
    func scrollKey(document: OpenDocument) -> String {
        "\(activeTabID?.uuidString ?? "")/\(document.id.base64EncodedString())"
    }

    @ObservationIgnored private(set) var vault: Vault?
    /// Syncing the open vault with a server (Settings → Sync).
    let sync = SyncController()
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var isAccessingScope = false
    @ObservationIgnored private var isReloading = false
    @ObservationIgnored private var reloadAgain = false
    @ObservationIgnored private var autosaves: [Data: Task<Void, Never>] = [:]
    /// How long typing must pause before an edit is saved.
    @ObservationIgnored private let autosaveDelay: Duration
    /// Whether opening and closing vaults updates the remembered last vault.
    @ObservationIgnored private let remembersVault: Bool

    init(remembersVault: Bool = true, autosaveDelay: Duration = .milliseconds(800)) {
        self.remembersVault = remembersVault
        self.autosaveDelay = autosaveDelay
        let tab = EditorTab()
        tabs = [tab]
        activeTabID = tab.id
        if remembersVault { recentVaults = VaultBookmark.recent() }
    }

    var vaultName: String? { vaultURL?.lastPathComponent }
    var activeTab: EditorTab? { tabs.first { $0.id == activeTabID } }

    /// The active tab's document.
    var openDocument: OpenDocument? {
        get { activeTab?.document }
        set {
            guard let newValue, let index = tabs.firstIndex(where: { $0.id == activeTabID }),
                  tabs[index].document?.id == newValue.id else { return }
            tabs[index].document = newValue
        }
    }

    var hasUnsavedChanges: Bool { activeTab?.needsSaving ?? false }

    /// Where new items go: the selected folder, else the active document's
    /// folder, else the root.
    var currentFolder: String {
        if let selectedFolder { return selectedFolder }
        guard let path = openDocument?.path, let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// Titles of the documents a pending action would discard.
    var pendingDocumentTitles: [String] {
        switch pendingAction {
        case .closeTab(let id), .replace(let id, _), .travel(let id, _):
            return tabs.filter { $0.id == id }.compactMap(\.document?.title)
        case .openVault, .closeVault:
            return tabs.filter(\.needsSaving).compactMap(\.document?.title)
        case nil:
            return []
        }
    }

    // MARK: Tabs

    func newTab() {
        let tab = EditorTab()
        let insertAt = tabs.firstIndex { $0.id == activeTabID }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: insertAt)
        activeTabID = tab.id
    }

    /// Shows a document: switches to its tab if one has it, otherwise loads it
    /// into the active tab (or a new tab when asked or when there is none).
    func open(_ id: Data, inNewTab: Bool = false) {
        selectedFolder = nil
        if let existing = tabs.first(where: { $0.document?.id == id }) {
            activeTabID = existing.id
            return
        }
        // A graph tab stays open; the document gets a tab of its own.
        if inNewTab || activeTab == nil || activeTab?.graph != nil { newTab() }
        guard let tab = activeTab else { return }
        perform(.replace(tab: tab.id, with: id))
    }

    private nonisolated static func attachments(in files: [VaultFile]) -> (paths: [String], fingerprint: Int) {
        var hasher = Hasher()
        var paths: [String] = []
        for file in files where file.kind != "markdown" {
            paths.append(file.path)
            hasher.combine(file.path)
            hasher.combine(file.modified)
        }
        return (paths, hasher.finalize())
    }

    /// Finds the files `![[embeds]]` show (images, drawn in the note), as
    /// a snapshot the editor can call from anywhere; `fingerprint` changes
    /// when the vault's files do, so the editor reloads its images.
    ///
    /// Notes are left out: they can't be shown as images, and saving the
    /// note being edited would otherwise change the fingerprint and make
    /// the editor restyle and lay out the whole note after every save.
    /// Called on every keystroke, so it does no work over the file list.
    func embedResolver(from sourcePath: String?) -> (resolve: @Sendable (String) -> URL?, fingerprint: Int) {
        let paths = attachments.paths
        let root = vaultURL
        var hasher = Hasher()
        hasher.combine(attachments.fingerprint)
        // Same-folder attachments win, so a moved note may resolve differently.
        hasher.combine(sourcePath.map { $0.split(separator: "/").dropLast().joined(separator: "/") })
        let resolve: @Sendable (String) -> URL? = { target in
            guard let root, let path = WikiLinkResolver.resolveAttachment(target, in: paths, from: sourcePath) else { return nil }
            return root.appending(path: path)
        }
        return (resolve, hasher.finalize())
    }

    /// Follows a `[[wiki link]]` from the open document. A link to a note that
    /// does not exist yet creates it at the vault's root, as Obsidian does.
    func openWikiLink(_ target: String, inNewTab: Bool = false) async {
        let paths = documents.map(\.path)
        if let path = WikiLinkResolver.resolve(target, in: paths, from: openDocument?.path),
           let entry = documents.first(where: { $0.path == path }) {
            open(entry.id, inNewTab: inNewTab)
            return
        }
        guard let vault, let name = WikiLinkResolver.linkPath(target) else { return }
        let path = name + ".md"
        do {
            let created = try await vault.create(path, "")
            await reloadDocuments()
            open(created.id, inNewTab: inNewTab)
        } catch {
            errorMessage = "“\(name)” could not be created. \(Self.describe(error))"
        }
    }

    /// The start of the note a `[[wiki link]]` points to, for hovering or
    /// long-pressing the link; nil when it points to no note yet.
    func wikiLinkPreview(_ target: String, from sourcePath: String?) -> WikiLinkPreview? {
        guard let root = vaultURL,
              let path = WikiLinkResolver.resolve(target, in: documents.map(\.path), from: sourcePath),
              let entry = documents.first(where: { $0.path == path }),
              let handle = try? FileHandle(forReadingFrom: root.appending(path: path)) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 6000) else { return nil }
        var text = String(decoding: data, as: UTF8.self)
        // Skip the front matter.
        if text.hasPrefix("---\n"), let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        return WikiLinkPreview(title: entry.displayTitle, text: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Opens a document scrolled to `line` (1-based).
    func open(_ id: Data, line: Int, inNewTab: Bool = false) {
        revealRequest = RevealRequest(documentID: id, line: line)
        open(id, inNewTab: inNewTab)
    }

    // MARK: Graph tabs

    /// Shows the vault's graph, or the active note's neighbourhood. Prefer
    /// its existing tab, then the active empty tab, otherwise a new tab.
    func openGraph(local: Bool = false) {
        let graph: GraphTab
        if local {
            guard let document = openDocument else { return }
            graph = GraphTab(mode: .local(document.id), centerTitle: document.title)
        } else {
            graph = GraphTab(mode: .global)
        }
        if let existing = tabs.first(where: { $0.graph?.mode == graph.mode }) {
            activeTabID = existing.id
            return
        }
        if let index = tabs.firstIndex(where: { $0.id == activeTabID }),
           tabs[index].document == nil, tabs[index].graph == nil,
           tabs[index].back.isEmpty, tabs[index].forward.isEmpty {
            tabs[index].graph = graph
            return
        }
        var tab = EditorTab()
        tab.graph = graph
        let insertAt = tabs.firstIndex { $0.id == activeTabID }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: insertAt)
        activeTabID = tab.id
    }

    // MARK: History

    var canGoBack: Bool { activeTab.map { !$0.back.isEmpty } ?? false }
    var canGoForward: Bool { activeTab.map { !$0.forward.isEmpty } ?? false }

    func goBack() { if let tab = activeTab, canGoBack { perform(.travel(tab: tab.id, step: -1)) } }
    func goForward() { if let tab = activeTab, canGoForward { perform(.travel(tab: tab.id, step: 1)) } }

    /// Shows the previous (or next) document in the tab's history, skipping
    /// ones that no longer exist.
    private func travel(_ tabID: UUID, step: Int) async {
        guard let index = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        let exists = { (id: Data) in self.documents.contains { $0.id == id } }
        tabs[index].back.removeAll { !exists($0) }
        tabs[index].forward.removeAll { !exists($0) }
        guard let target = step < 0 ? tabs[index].back.last : tabs[index].forward.last else { return }
        await load(target, into: tabID) { tab, previous in
            if step < 0 {
                tab.back.removeLast()
                if let previous { tab.forward.append(previous) }
            } else {
                tab.forward.removeLast()
                if let previous { tab.back.append(previous) }
            }
        }
    }

    /// Loads a document into a tab. By default the document it replaces goes
    /// on the tab's back list; `history` changes that.
    private func load(_ id: Data, into tabID: UUID,
                      history: ((inout EditorTab, Data?) -> Void)? = nil) async {
        // Opening a graph can claim an empty tab while an earlier document
        // request is still queued or reading. The newer graph must win.
        guard let vault, let entry = documents.first(where: { $0.id == id }),
              tabs.contains(where: { $0.id == tabID && $0.graph == nil }) else { return }
        let session = self.session
        do {
            let (document, content) = try await vault.read(entry.path)
            guard self.session == session,
                  let index = tabs.firstIndex(where: { $0.id == tabID && $0.graph == nil }) else { return }
            let previous = tabs[index].document?.id
            if let history {
                history(&tabs[index], previous)
            } else if let previous, previous != id {
                tabs[index].back.append(previous)
                tabs[index].forward.removeAll()
            }
            tabs[index].document = OpenDocument(document, text: Self.text(content))
            tabs[index].graph = nil
        } catch {
            guard self.session == session,
                  tabs.contains(where: { $0.id == tabID && $0.graph == nil }) else { return }
            errorMessage = "“\(entry.displayTitle)” could not be opened. \(Self.describe(error))"
            await reloadDocuments()
        }
    }

    func activateTab(_ id: UUID) { activeTabID = id }

    /// Moves a dragged tab to where `target` is, shifting the tabs between.
    func moveTab(_ id: UUID, to target: UUID) {
        guard id != target, let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == target }) else { return }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
    }

    /// ⌘1–⌘8 pick that tab; ⌘9 always picks the last one.
    func activateTab(number: Int) {
        guard !tabs.isEmpty else { return }
        let index = number >= 9 ? tabs.count - 1 : number - 1
        if tabs.indices.contains(index) { activeTabID = tabs[index].id }
    }

    func requestCloseTab(_ id: UUID? = nil) {
        guard let id = id ?? activeTabID, tabs.contains(where: { $0.id == id }) else { return }
        perform(.closeTab(id))
    }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if tabs.isEmpty {
            tabs = [EditorTab()]
            activeTabID = tabs[0].id
        } else if activeTabID == id {
            activeTabID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    // MARK: Requests that save first, and ask only if saving fails

    func requestOpenVault(_ url: URL) { perform(.openVault(url)) }

    /// Opens the server vault `name`, keeping its notes in the app's own
    /// storage and syncing them as they change.
    func openCloudVault(_ name: String) {
        guard let server = cloud.server, let token = cloud.token else { return }
        do {
            let folder = try cloud.folder(for: name)
            let path = VaultPath.canonical(folder)
            let saved = SyncConfiguration.load(for: path)
            if saved?.server != server || saved?.vault != name || SyncCredentials.token(for: path) != token {
                sync.pendingSetup = .init(vaultPath: path, server: server, token: token, remoteVault: name)
            }
            requestOpenVault(folder)
        } catch {
            errorMessage = "“\(name)” could not be opened. \(Self.describe(error))"
        }
    }

    /// The server vault the open vault is, if it is one.
    var openCloudVaultName: String? {
        guard let vaultURL, CloudVaults.contains(vaultURL) else { return nil }
        return vaultURL.lastPathComponent
    }
    func requestCloseVault() { perform(.closeVault) }

    /// Saves and closes the open vault, and returns once it is closed.
    /// False (still open) if edits couldn't be saved.
    func closeAndWait() async -> Bool {
        guard await saveAll() else { return false }
        await closeVault(forget: true)
        return true
    }

    /// Retry saving (true), discard the edits (false) or cancel (nil) the pending action.
    func resolvePendingAction(save: Bool?) async {
        guard let action = pendingAction else { return }
        pendingAction = nil
        guard let save else { return }
        if save {
            guard await saveAll(affectedBy: action) else { pendingAction = action; return }
        }
        await run(action)
    }

    /// Saves whatever `action` would replace, then runs it. If something
    /// cannot be saved (a conflict, say), asks before discarding it.
    private func perform(_ action: PendingAction) {
        Task {
            if await saveAll(affectedBy: action) {
                await run(action)
            } else {
                pendingAction = action
            }
        }
    }

    private func saveAll(affectedBy action: PendingAction) async -> Bool {
        let affected: [EditorTab]
        switch action {
        case .closeTab(let id), .replace(let id, _), .travel(let id, _): affected = tabs.filter { $0.id == id }
        case .openVault, .closeVault: affected = tabs
        }
        var saved = true
        for document in affected.compactMap(\.document) where document.isDirty || document.isMissing {
            if await self.save(document.id) == false { saved = false }
        }
        return saved
    }

    private func run(_ action: PendingAction) async {
        switch action {
        case .closeTab(let id): closeTab(id)
        case .replace(let tab, let document): await load(document, into: tab)
        case .travel(let tab, let step): await travel(tab, step: step)
        case .openVault(let url): await openVault(at: url)
        case .closeVault: await closeVault(forget: true)
        }
    }

    // MARK: Vault lifecycle

    func restoreLastVault() async {
        guard remembersVault, vault == nil, let url = VaultBookmark.restore() else { return }
        await openVault(at: url)
    }

    private func openVault(at url: URL) async {
        await closeVault(forget: false)
        let session = UUID()
        self.session = session
        isAccessingScope = url.startAccessingSecurityScopedResource()
        vaultURL = url
        isOpening = true
        indexState = .indexing
        defer { if self.session == session { isOpening = false } }

        let onEvent: @Sendable (VaultEvent) -> Void = { [weak self] event in
            // `discovered` is the total tracked file count on every scan, so an
            // idle periodic scan emits `.indexChanged` with zero actual changes.
            if case .indexChanged(let report) = event,
               report.revisionsCreated == 0,
               report.deleted == 0,
               report.renamed == 0,
               report.invalidMarkdown == 0 {
                return
            }
            Task { @MainActor in
                guard let self, self.session == session else { return }
                self.sync.vaultChanged()
                await self.reloadDocuments()
            }
        }
        // The backend wants a canonical absolute path: no symlinks, no trailing slash.
        let path = VaultPath.canonical(url)
        do {
            let vault = try await Task.detached {
                try Vault(at: path, options: Vault.Options(monitor: Self.monitorSettings, onEvent: onEvent))
            }.value
            guard self.session == session else {
                await Self.close(vault)
                return
            }
            self.vault = vault
            sidebar.load(for: URL(fileURLWithPath: path), legacyPath: path)
            settings.attach(to: URL(fileURLWithPath: path))
            settings.onWrite = { [weak self] in self?.sync.vaultChanged() }
            sync.beforeSync = { [weak self] in self?.settings.flush() }
            sync.onApplied = { [weak self] in Task { await self?.reloadDocuments() } }
            sync.attach(vault, key: path)
            bookmarks.attach(vault)
            bookmarks.onError = { [weak self] in self?.errorMessage = $0 }
            if remembersVault {
                VaultBookmark.remember(url)
                recentVaults = VaultBookmark.recent()
            }
            await reloadDocuments()
        } catch {
            guard self.session == session else { return }
            await closeVault(forget: true)
            if remembersVault {
                VaultBookmark.remove(url)
                recentVaults = VaultBookmark.recent()
            }
            errorMessage = "“\(url.lastPathComponent)” could not be opened as a vault. \(Self.describe(error))"
        }
    }

    /// iOS has no FSEvents: outside edits (Files, other apps) are found by
    /// rescanning, often while the app is in front, and on returning to it.
    private nonisolated static var monitorSettings: VaultMonitorSettings {
        #if os(macOS)
        VaultMonitorSettings()
        #else
        VaultMonitorSettings(fallbackRescan: 5)
        #endif
    }

    /// Closes the backend session and releases folder access.
    private func closeVault(forget: Bool) async {
        let vault = self.vault
        self.vault = nil
        sync.detach()
        bookmarks.attach(nil)
        session = nil
        documents = []
        files = []
        diskDates = [:]
        emptyFolders = []
        selectedFolder = nil
        newItemDraft = nil
        tabs = [EditorTab()]
        activeTabID = tabs[0].id
        indexState = .none
        isOpening = false
        // Pending writes into the vault's .andesite folder go out while
        // the folder is still reachable.
        sidebar.load(for: nil)
        settings.attach(to: nil)
        if isAccessingScope { vaultURL?.stopAccessingSecurityScopedResource() }
        isAccessingScope = false
        vaultURL = nil
        if forget, remembersVault { VaultBookmark.closedVault() }
        if let vault { await Self.close(vault) }
    }

    private nonisolated static func close(_ vault: Vault) async {
        await Task.detached { try? vault.close() }.value
    }

    // MARK: Document list

    /// Reloads every page of the index. Calls that arrive while a reload is
    /// running cause one more pass, so no change reported meanwhile is lost.
    func reloadDocuments() async {
        guard let vault, let session else { return }
        if isReloading { reloadAgain = true; return }
        isReloading = true
        defer {
            isReloading = false
            // A reload asked for by a vault opened meanwhile runs now.
            if reloadAgain, self.session != session {
                reloadAgain = false
                Task { await self.reloadDocuments() }
            }
        }
        repeat {
            reloadAgain = false
            do {
                let all = try await Self.allDocuments(in: vault)
                guard self.session == session else { return }
                settings.reload()
                var changed = false
                if documents != all { documents = all; changed = true }
                if let loadedFiles = try? await vault.files(), files != loadedFiles {
                    files = loadedFiles
                    changed = true
                }
                if let root = vaultURL {
                    let paths = files.map(\.path)
                    let dates = await Task.detached { Self.diskDates(root: root, paths: paths) }.value
                    guard self.session == session else { return }
                    if diskDates != dates { diskDates = dates }
                }
                sidebar.keepFolders(Self.folderIDs(files.map(\.path) + all.map(\.path), emptyFolders))
                let filteredFolders = emptyFolders.filter { folder in !all.contains { $0.path.hasPrefix(folder + "/") } }
                if emptyFolders != filteredFolders { emptyFolders = filteredFolders }
                if indexState != .ready { indexState = .ready; changed = true }
                for document in tabs.compactMap(\.document) {
                    if await reconcile(document.id) { changed = true }
                }
                // Moves (here, by sync or outside) also move bookmarks.
                if await bookmarks.reload() { changed = true }
                if changed || indexGeneration == 0 { indexGeneration += 1 }
            } catch VaultRuntimeError.indexNotReady {
                // The watcher reports `.indexReady` when the first scan ends.
                guard self.session == session else { return }
                indexState = .indexing
                // Normally `.indexReady` reloads, but it can fire before the
                // vault is attached and be lost; check again shortly.
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(500))
                    guard let self, self.session == session, self.indexState == .indexing else { return }
                    await self.reloadDocuments()
                }
            } catch {
                guard self.session == session else { return }
                errorMessage = String(localized: "The document list could not be loaded. \(Self.describe(error))")
            }
        } while reloadAgain && self.session == session
    }

    private nonisolated static func diskDates(root: URL, paths: [String]) -> [String: FileDates] {
        var result: [String: FileDates] = [:]
        for path in paths {
            guard let values = try? root.appending(path: path).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]),
                  let modified = values.contentModificationDate else { continue }
            result[path] = FileDates(created: values.creationDate ?? modified, modified: modified)
        }
        return result
    }

    /// The backend accepts at most 100 documents per page.
    private nonisolated static let pageSize = 100

    private nonisolated static func allDocuments(in vault: Vault) async throws -> [IndexedDocument] {
        var result: [IndexedDocument] = []
        var seen = Set<Data>()
        var offset = 0
        while true {
            let page = try await vault.documents(limit: Self.pageSize, offset: offset)
            for document in page.documents where document.kind == "markdown" && seen.insert(document.id).inserted {
                result.append(document)
            }
            guard let next = page.nextOffset else { break }
            offset = next
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Brings an open document in line with a refreshed list: follows
    /// renames, picks up outside edits, and flags deletions and conflicts.
    @discardableResult
    private func reconcile(_ id: Data) async -> Bool {
        guard let vault, let current = document(id) else { return false }
        guard let entry = documents.first(where: { $0.id == id }) else {
            if current.isDirty {
                if !current.isMissing {
                    update(id) { $0.isMissing = true }
                    return true
                }
            } else if let index = tabs.firstIndex(where: { $0.document?.id == id }) {
                tabs[index].document = nil
                return true
            }
            return false
        }
        var changed = false
        if current.path != entry.path || current.title != entry.displayTitle || current.isMissing {
            update(id) {
                $0.path = entry.path
                $0.title = entry.displayTitle
                $0.isMissing = false
            }
            changed = true
        }
        guard entry.revisionID != current.revision else { return changed }
        // The list may predate our own save; confirm against the current head.
        guard let (head, content) = try? await vault.read(entry.path),
              let latest = document(id), head.revisionID != latest.revision else { return changed }
        if latest.isDirty {
            update(id) { $0.hasConflict = true }
        } else {
            update(id) { $0 = OpenDocument(head, text: Self.text(content)) }
        }
        return true
    }

    // MARK: Editing and saving

    /// Changes the active document's text and saves it once typing pauses.
    func edit(_ text: String) {
        guard let id = openDocument?.id, openDocument?.text != text else { return }
        openDocument?.text = text
        autosaves[id]?.cancel()
        autosaves[id] = Task { [autosaveDelay] in
            try? await Task.sleep(for: autosaveDelay)
            guard !Task.isCancelled else { return }
            await self.save(id)
        }
    }

    /// Saves every edited document now (before quitting, for example).
    func saveAll() async -> Bool {
        await saveAll(affectedBy: .closeVault)
    }

    /// Saves a document (the active one by default) if the vault still holds
    /// the revision it was based on. Returns false, keeping the edits, if not.
    @discardableResult
    func save(_ id: Data? = nil) async -> Bool {
        guard let vault, let document = document(id ?? openDocument?.id) else { return true }
        autosaves[document.id]?.cancel()
        autosaves[document.id] = nil
        guard document.isDirty || document.isMissing else { return true }
        guard !document.hasConflict else { return false }
        let original = document.text
        let text = StraightQuotes.normalize(original)
        do {
            let saved = document.isMissing
                ? try await vault.create(document.path, text)
                : try await vault.update(document.path, text, revision: document.revision)
            markSaved(saved, text: text, of: document.id, replacing: original)
            await reloadDocuments()
            return true
        } catch VaultError.conflict {
            update(document.id) { $0.hasConflict = true }
        } catch VaultError.notFound {
            update(document.id) { $0.isMissing = true }
            errorMessage = "“\(document.title)” no longer exists. Save again to recreate it."
        } catch {
            errorMessage = "“\(document.title)” could not be saved. \(Self.describe(error))"
        }
        return false
    }

    /// Resolves the active document's conflict by saving its text over the current revision.
    func overwriteWithEditorText() async {
        guard let vault, let document = openDocument else { return }
        do {
            let head = try await vault.document(document.path)
            let text = StraightQuotes.normalize(document.text)
            let saved = try await vault.update(document.path, text, revision: head.revisionID)
            markSaved(saved, text: text, of: document.id, replacing: document.text)
            update(document.id) { $0.hasConflict = false }
            await reloadDocuments()
        } catch {
            errorMessage = "“\(document.title)” could not be saved. \(Self.describe(error))"
        }
    }

    /// Resolves the active document's conflict by discarding its text.
    func reloadFromVault() async {
        guard let vault, let document = openDocument else { return }
        do {
            let (head, content) = try await vault.read(document.path)
            update(document.id) { $0 = OpenDocument(head, text: Self.text(content)) }
        } catch {
            errorMessage = "“\(document.title)” could not be reloaded. \(Self.describe(error))"
        }
    }

    /// `text` is what was written; when it differs from the editor's
    /// `original` (curly quotes made straight), the editor takes it too,
    /// unless the user has typed since.
    private func markSaved(_ saved: IndexedDocument, text: String, of id: Data, replacing original: String? = nil) {
        update(id) {
            $0.revision = saved.revisionID
            $0.savedText = text
            $0.isMissing = false
            if let original, text != original, $0.text == original { $0.text = text }
        }
    }

    // MARK: Creating documents and folders

    /// Creates an empty note in `folder` (a vault-relative path, "" for the
    /// root) and opens it in the active tab.
    @discardableResult
    func createDocument(named name: String, in folder: String = "") async -> Data? {
        guard let vault, let relative = Self.relativePath(name, in: folder) else { return nil }
        let path = relative.lowercased().hasSuffix(".md") ? relative : relative + ".md"
        do {
            let created = try await vault.create(path, "")
            await reloadDocuments()
            open(created.id)
            return created.id
        } catch VaultError.alreadyExists {
            errorMessage = "A document named “\(path)” already exists."
        } catch {
            errorMessage = "“\(path)” could not be created. \(Self.describe(error))"
        }
        return nil
    }

    func createFolder(named name: String, in folder: String = "") async {
        guard let vault, let path = Self.relativePath(name, in: folder) else { return }
        do {
            try await vault.createDirectory(path)
            emptyFolders.insert(path)
        } catch VaultError.alreadyExists {
            errorMessage = "A folder named “\(path)” already exists."
        } catch {
            errorMessage = "“\(path)” could not be created. \(Self.describe(error))"
        }
    }

    /// Moves or renames a document (`path` ends in .md) or a folder to
    /// `newPath`; links to it are updated. Open tabs follow the move.
    func move(_ path: String, to newPath: String) async {
        guard let vault else { return }
        var destination = newPath.trimmingCharacters(in: .whitespacesAndNewlines)
        while destination.hasSuffix("/") { destination.removeLast() }
        guard !destination.isEmpty, destination != path else { return }
        do {
            if let document = documents.first(where: { $0.path == path }) {
                if !destination.lowercased().hasSuffix(".md") { destination += ".md" }
                if self.document(document.id) != nil { guard await save(document.id) else { return } }
                // Saving refreshes the list, so it holds the current revision.
                let revision = documents.first { $0.id == document.id }?.revisionID ?? document.revisionID
                let moved = try await vault.move(path, to: destination, revision: revision)
                update(moved.id) {
                    $0.path = moved.path
                    $0.title = moved.displayTitle
                    $0.revision = moved.revisionID
                }
            } else {
                try await vault.moveDirectory(path, to: destination)
                if selectedFolder == path { selectedFolder = destination }
                if emptyFolders.remove(path) != nil { emptyFolders.insert(destination) }
            }
            await reloadDocuments()
        } catch VaultError.alreadyExists {
            errorMessage = "“\(destination)” already exists."
        } catch VaultError.conflict {
            errorMessage = "“\(path)” changed while it was being moved. Try again."
        } catch {
            errorMessage = "“\(path)” could not be moved. \(Self.describe(error))"
        }
    }

    /// A new document is created at once as "Untitled" (numbered when taken)
    /// and opened with its title ready to type over; a new folder is named
    /// inline in the tree first.
    func beginNewItem(_ kind: NewItemKind, in folder: String? = nil) {
        guard vaultURL != nil else { return }
        switch kind {
        case .document: Task { await createUntitledDocument(in: folder ?? currentFolder) }
        case .folder: newItemDraft = NewItemDraft(kind: kind, folder: folder ?? currentFolder)
        }
    }

    /// The document whose title field should take focus (a new one).
    var titleFocusRequest: Data?

    /// What a new note is called, as in Obsidian: "무제" in Korean.
    nonisolated static var untitledName: String {
        Locale.preferredLanguages.first?.hasPrefix("ko") == true ? "무제" : "Untitled"
    }

    func createUntitledDocument(in folder: String) async {
        let taken = Set(documents.map { $0.path.lowercased() })
        let prefix = folder.isEmpty ? "" : folder + "/"
        var name = Self.untitledName, number = 1
        while taken.contains((prefix + name + ".md").lowercased()) {
            name = "\(Self.untitledName) \(number)"
            number += 1
        }
        if let created = await createDocument(named: name, in: folder) { titleFocusRequest = created }
    }

    // MARK: Tags

    /// The tag whose notes the search sidebar lists, after a `#tag` is clicked.
    var tagFilter: String?

    /// The notes with `tag`, in their `tags` property or written in the text.
    func notes(taggedWith tag: String) async -> [IndexedDocument] {
        guard let vault, let filter = try? ObsidianFilter(tag: tag) else { return [] }
        // The backend returns at most 100 notes a page.
        var notes: [IndexedDocument] = [], offset: Int? = 0
        while let next = offset, let page = try? await vault.documents(limit: 100, offset: next, filter: filter) {
            notes += page.documents
            offset = page.nextOffset
        }
        return notes
    }

    /// Adds `tag` to the note's `tags` property.
    func addTag(_ tag: String, to id: Data) async {
        await editFrontmatter(of: id) { try Frontmatter.addingTag(tag, to: $0) }
    }

    /// Removes `tag` from the note's `tags` property. Tags in the text stay.
    func removeTag(_ tag: String, from id: Data) async {
        await editFrontmatter(of: id) { try Frontmatter.removingTag(tag, from: $0) }
    }

    /// Every tag in the vault, for suggestions.
    func vaultTags() async -> [String] {
        guard let vault else { return [] }
        var result: [String] = []
        var offset = 0
        while let page = try? await vault.tags(limit: 100, offset: offset) {
            result += page.tags.map(\.tag)
            guard let next = page.nextOffset, result.count < 2000 else { break }
            offset = next
        }
        return result
    }

    // MARK: Properties

    /// Sets (or with nil removes) a property of the open document `id`.
    func setProperty(_ name: String, to value: PropertyValue?, of id: Data) async {
        await editFrontmatter(of: id) { try Frontmatter.setting(name, to: value, in: $0) }
    }

    /// Renames a property, keeping its value.
    func renameProperty(_ name: String, to newName: String, value: PropertyValue, of id: Data) async {
        let newName = newName.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != name else { return }
        await editFrontmatter(of: id) {
            try Frontmatter.setting(newName, to: value, in: Frontmatter.setting(name, to: nil, in: $0))
        }
    }

    /// Changes the frontmatter of the open document `id` by applying
    /// `edit` to the text in its editor (unsaved edits included), then
    /// saves it like any other edit. The file is never edited behind the
    /// editor's back: if the vault has a newer revision, the save stops at
    /// the usual conflict and nothing is overwritten.
    @discardableResult
    func editFrontmatter(of id: Data, _ edit: (Data) throws -> Data) async -> Bool {
        guard let current = document(id) else { return false }
        let edited: String
        do {
            edited = Self.text(try edit(Data(current.text.utf8)))
        } catch VaultError.unsupported(let reason) {
            errorMessage = String(localized: "The properties of “\(current.title)” couldn’t be changed: \(reason).")
            return false
        } catch {
            errorMessage = String(localized: "The properties of “\(current.title)” couldn’t be changed. \(Self.describe(error))")
            return false
        }
        guard edited != current.text else { return true }
        update(id) { $0.text = edited }
        return await save(id)
    }

    // MARK: Links and graph (as indexed)

    /// The note's outgoing links, or with `.incoming` its backlinks (with
    /// the line around each), as of its last indexed revision.
    func links(of path: String, direction: VaultLinkDirection) async throws -> [VaultLinkMention] {
        guard let vault else { return [] }
        var result: [VaultLinkMention] = []
        var offset = 0
        while true {
            let page = try await vault.links(path, direction: direction, limit: 500, offset: offset,
                                             excerpts: direction == .incoming)
            result += page.mentions
            guard let next = page.nextOffset, result.count < 2000 else { return result }
            offset = next
        }
    }

    /// A snapshot of the open vault's link graph; nil without a vault.
    func graph() async throws -> VaultGraph? {
        guard let vault else { return nil }
        return try await vault.graph()
    }

    /// Changes whenever another vault is opened, so late results for the
    /// previous one can be told apart.
    var vaultSession: UUID? { session }

    /// Opens a file that isn't a note in its default app (on iOS, a preview).
    func openInDefaultApp(_ path: String) {
        guard let vaultURL else { return }
        #if os(macOS)
        NSWorkspace.shared.open(vaultURL.appending(path: path))
        #else
        filePreview = vaultURL.appending(path: path)
        #endif
    }

    /// A file that isn't a note, for the iOS app to preview.
    var filePreview: URL?

    /// Renames the document `id` to `title` in the same folder.
    func rename(_ id: Data, to title: String) async {
        guard let document = document(id) else { return }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != document.title else { return }
        guard !title.contains("/"), !title.contains(":"), !title.hasPrefix(".") else {
            errorMessage = "A title can’t contain “/” or “:”, or start with “.”."
            return
        }
        let folder = document.path.split(separator: "/").dropLast().joined(separator: "/")
        await move(document.path, to: (folder.isEmpty ? "" : folder + "/") + title + ".md")
    }

    /// Creates the drafted item with `name` (an empty name cancels).
    func commitNewItem(named name: String) async {
        guard let draft = newItemDraft else { return }
        newItemDraft = nil
        switch draft.kind {
        case .document: await createDocument(named: name, in: draft.folder)
        case .folder: await createFolder(named: name, in: draft.folder)
        }
    }

    /// Moves a document or folder into `folder` ("" for the root), keeping its name.
    func move(_ path: String, intoFolder folder: String) async {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        let destination = folder.isEmpty ? name : folder + "/" + name
        guard destination != path, !(folder + "/").hasPrefix(path + "/") else { return }
        await move(path, to: destination)
    }

    private nonisolated static func relativePath(_ name: String, in folder: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return folder.isEmpty ? trimmed : folder + "/" + trimmed
    }

    // MARK: Search

    /// Finds `query` anywhere in the notes (substring matching, through the
    /// backend). Throws `CancellationError` when the calling task is cancelled.
    func searchText(_ query: String, caseSensitive: Bool) async throws -> [TextSearchResult] {
        guard let vault, !query.isEmpty else { return [] }
        return try await vault.searchText(query, caseSensitive: caseSensitive)
    }

    // MARK: Helpers

    /// The open document `id`, in whichever tab shows it.
    func document(_ id: Data?) -> OpenDocument? {
        guard let id else { return nil }
        return tabs.lazy.compactMap(\.document).first { $0.id == id }
    }

    /// Applies `body` to the open document `id`, in whichever tab shows it.
    private func update(_ id: Data, _ body: (inout OpenDocument) -> Void) {
        guard let index = tabs.firstIndex(where: { $0.document?.id == id }) else { return }
        body(&tabs[index].document!)
    }

    private nonisolated static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    /// Every folder that holds `paths` or is in `empty`, as tree IDs ("A/", "A/B/").
    nonisolated static func folderIDs(_ paths: [String], _ empty: Set<String>) -> Set<String> {
        var ids = Set<String>()
        for path in paths {
            var prefix = ""
            for part in path.split(separator: "/").dropLast() { prefix += part + "/"; ids.insert(prefix) }
        }
        for folder in empty {
            var prefix = ""
            for part in folder.split(separator: "/") { prefix += part + "/"; ids.insert(prefix) }
        }
        return ids
    }

    nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case let error as VaultError: return error.description.prefix(1).uppercased() + error.description.dropFirst() + "."
        case VaultRuntimeError.indexNotReady: return String(localized: "The vault is still indexing. Try again in a moment.")
        case ProcessLockError.unavailable: return String(localized: "It is already open in another window or app.")
        case VaultOpenError.stateHistoryRequiresMigration: return String(localized: "The folder was moved or copied from another vault.")
        case VaultPathRegistryError.invalidVaultPath, VaultPathRegistryError.invalidDirectory:
            return String(localized: "The folder or one of its parent folders can't be used.")
        default: return "(\(String(describing: error)))"
        }
    }
}

/// Scroll the editor showing `documentID` to `line`.
struct RevealRequest: Equatable {
    let documentID: Data
    let line: Int
    let id = UUID()
}
