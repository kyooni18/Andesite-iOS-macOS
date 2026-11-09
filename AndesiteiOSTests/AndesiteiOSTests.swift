import Foundation
import Testing
import AndesiteCore
@testable import Andesite

/// The iOS app end to end on disposable vaults: Files storage, editing and
/// saving, outside changes, search, wiki links, the inspector and graph,
/// lifecycle, and (when a test server is running) server vaults.
@MainActor @Suite(.serialized)
final class AndesiteiOSTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "AndesiteTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    struct TimedOut: Error { let what: String }

    // MARK: Helpers

    private func until(_ what: String, timeout: Double = 15, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { throw TimedOut(what: what) }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// A vault in a scratch "Documents" folder, opened the way the vault list does.
    private func openVault(_ files: [String: String]) async throws -> AppState {
        let library = VaultLibrary(root: root)
        let url = try library.create(named: "Test")
        for (path, text) in files {
            let file = url.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let state = AppState(model: VaultModel(remembersVault: false, autosaveDelay: .seconds(60)), library: library)
        await state.open(.local("Test"))
        if let error = state.model.errorMessage { Issue.record("Opening failed: \(error)") }
        try await until("the vault to be indexed") {
            state.model.indexState == .ready && state.model.documents.count >= files.keys.filter { $0.hasSuffix(".md") }.count
        }
        return state
    }

    private func id(_ path: String, _ model: VaultModel) -> Data? {
        model.documents.first { $0.path == path }?.id
    }

    // MARK: Files

    @Test func testLocalVaultsAreFoldersInDocumentsWithStateKeptOutside() throws {
        // The app declares its Documents folder to Files (On My iPhone › Andesite).
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["UIFileSharingEnabled"] as? Bool == true)
        #expect(info["LSSupportsOpeningDocumentsInPlace"] as? Bool == true)
        #expect(VaultLibrary().root.standardizedFileURL == URL.documentsDirectory.standardizedFileURL)

        let library = VaultLibrary(root: root)
        let url = try library.create(named: "Personal", welcome: true)
        #expect(FileManager.default.fileExists(atPath: url.appending(path: "Welcome.md").path(percentEncoded: false)))
        #expect(library.localVaults.map(\.name) == ["Personal"])
        #expect(throws: (any Error).self) { try library.create(named: "Personal") }
        #expect(throws: (any Error).self) { try library.create(named: "a/b") }

        // Catalogs and stored versions live in Application Support, never in Documents.
        var path = url.path(percentEncoded: false)
        while path.hasSuffix("/") { path.removeLast() }
        let state = try Vault.plannedStateDirectory(vaultDirectory: path)
        #expect(state.contains("/Library/Application Support/Andesite/"))
        #expect(!(state.hasPrefix(URL.documentsDirectory.path(percentEncoded: false))))
        #expect(CloudVaults.root.path(percentEncoded: false).contains("/Library/Application Support/"))

        let renamed = try library.rename(library.localVaults[0], to: "Notes")
        #expect(library.localVaults.map(\.name) == ["Notes"])
        try library.delete(library.localVaults[0])
        #expect(!(FileManager.default.fileExists(atPath: renamed.path(percentEncoded: false))))
        #expect(library.localVaults.isEmpty)
    }

    /// On a device the container is under /var, a symlink to /private/var;
    /// the Mac's /tmp is the same kind of symlink, visible to the Simulator.
    @Test func vaultsOpenThroughASymlinkedParentLikeADevicesVar() async throws {
        let folder = URL(fileURLWithPath: "/tmp/AndesiteSymlinkTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: VaultPath.canonical(folder))) }
        // What failed: "/tmp/…" goes through the symlink and is refused.
        #expect(folder.resolvingSymlinksInPath().path(percentEncoded: false).hasPrefix("/tmp/"))
        #expect(throws: (any Error).self) { try Vault(at: folder.resolvingSymlinksInPath().path(percentEncoded: false)) }
        let path = VaultPath.canonical(folder)
        #expect(path.hasPrefix("/private/tmp/"))
        let vault = try Vault(at: path)
        try vault.close()
        let model = VaultModel(remembersVault: false)
        model.requestOpenVault(folder)
        try await until("the vault to open") { model.indexState == .ready || model.errorMessage != nil }
        #expect(model.errorMessage == nil)
        #expect(VaultPath.realPath("/tmp/does/not/exist") == "/private/tmp/does/not/exist")
    }

    // MARK: Editing

    @Test func testEditingSavesTheExactSourceAndOutsideChangesAreNeverOverwritten() async throws {
        let original = "---\ntags: [일기]\naliases: [\"Day\"]\n---\n# 오늘\n\n- [ ] 할 일 ^task-1\n\t* nested  \n"
        let state = try await openVault(["Daily.md": original])
        let model = state.model
        let file = root.appending(path: "Test/Daily.md")
        state.openDocument(try #require(id("Daily.md", model)))
        try await until("the note to open") { model.openDocument?.text == original }

        // An edit is saved byte for byte: no smart quotes, no normalisation.
        let edited = original + "\"Straight\" -- quotes, 한글 \u{1100}\u{1161} jamo.\n"
        model.edit(edited)
        #expect(model.hasUnsavedChanges)
        let saved = await model.save()
        #expect(saved)
        #expect(try Data(contentsOf: file) == Data(edited.utf8))

        // Another app (Files, say) changes the note while it's clean: Andesite follows.
        let outside = edited + "Added in Files.\n"
        try Data(outside.utf8).write(to: file)
        await model.refreshFromDisk()
        try await until("the outside change to arrive") { model.openDocument?.text == outside }

        // Changed outside while there are unsaved edits: a conflict, and the
        // other app's version stays on disk until the user chooses.
        model.edit(outside + "My edit.\n")
        let theirs = outside + "Their edit.\n"
        try Data(theirs.utf8).write(to: file)
        await model.refreshFromDisk()
        _ = await model.save()
        try await until("the conflict") { model.openDocument?.hasConflict == true }
        #expect(try String(contentsOf: file, encoding: .utf8) == theirs)
        await model.overwriteWithEditorText()
        #expect(try String(contentsOf: file, encoding: .utf8) == outside + "My edit.\n")
    }

    // MARK: Search, links, inspector, graph

    @Test func testSearchWikiLinksInspectorAndGraph() async throws {
        let state = try await openVault([
            "Ideas.md": "# Ideas\nSee [[Plan]] about #project.\n",
            "Projects/Plan.md": "# Plan\nThe 계획 is here.\n",
        ])
        let model = state.model

        let results = try await model.searchText("계획", caseSensitive: false)
        #expect(results.map(\.path) == ["Projects/Plan.md"])
        let tagged = await model.notes(taggedWith: "project")
        #expect(tagged.map(\.path) == ["Ideas.md"])

        state.openDocument(try #require(id("Ideas.md", model)))
        try await until("the note to open") { model.openDocument?.path == "Ideas.md" }
        await model.openWikiLink("Plan")
        try await until("the link to open") { model.openDocument?.path == "Projects/Plan.md" }
        #expect(model.openDocument?.path == "Projects/Plan.md")
        #expect(model.canGoBack)
        model.goBack()
        try await until("going back") { model.openDocument?.path == "Ideas.md" }

        // A link to a missing note creates it.
        await model.openWikiLink("New Idea")
        try await until("the new note") { model.openDocument?.path == "New Idea.md" }

        // The inspector: backlinks from the index, the outline from unsaved text.
        state.openDocument(try #require(id("Projects/Plan.md", model)))
        try await until("the note to open") { model.openDocument?.path == "Projects/Plan.md" }
        let inspector = InspectorModel(debounce: .zero)
        await inspector.refresh(from: model)
        #expect(inspector.backlinks.map(\.path) == ["Ideas.md"])
        model.edit("# Plan\n## Unsaved heading\n")
        await inspector.refresh(from: model)
        #expect(inspector.analysis.headings.map(\.title) == ["Plan", "Unsaved heading"])

        // The graph has both notes and the link between them.
        let store = GraphStore()
        store.refresh(from: model)
        try await until("the graph") { store.data != nil }
        let data = try #require(store.data)
        let ideas = try #require(data.nodes.firstIndex { $0.path == "Ideas.md" })
        let plan = try #require(data.nodes.firstIndex { $0.path == "Projects/Plan.md" })
        #expect(data.edges.contains { Int($0.source) == ideas && Int($0.target) == plan })
        let session = store.localSession(for: try #require(id("Projects/Plan.md", model)))
        #expect(Set(session.subset.nodes.compactMap { data.nodes[Int($0)].path }).intersection(["Ideas.md", "Projects/Plan.md"]).count == 2)
    }

    // MARK: Lifecycle

    @Test func testBackgroundSavesAndReturningCatchesUpWithFiles() async throws {
        let state = try await openVault(["Note.md": "Hello\n"])
        let model = state.model
        state.openDocument(try #require(id("Note.md", model)))
        try await until("the note to open") { model.openDocument != nil }
        model.edit("Hello, world\n")

        await state.didEnterBackground()
        #expect(try String(contentsOf: root.appending(path: "Test/Note.md"), encoding: .utf8) == "Hello, world\n")

        // While "suspended", a note arrives through Files.
        try Data("From Files\n".utf8).write(to: root.appending(path: "Test/Dropped.md"))
        await state.didBecomeActive()
        try await until("the new note to be listed") { self.id("Dropped.md", model) != nil }

        // Importing copies files in through the backend.
        let source = root.appending(path: "Import.md")
        try Data("Imported\n".utf8).write(to: source)
        let count = await model.importItems([source], into: "Inbox Notes")
        #expect(count == 1)
        #expect(id("Inbox Notes/Import.md", model) != nil)

        await state.closeVault()
        #expect(model.vaultURL == nil)
    }

    // MARK: Server vaults

    /// Needs a local server: ANDESITE_TEST_SERVER (http://127.0.0.1:port),
    /// ANDESITE_TEST_TOKEN and ANDESITE_TEST_SERVER_ROOT (its vault folder).
    @Test func testServerVaultSyncsKeepsALocalCopyAndRecoversAfterBeingOffline() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let server = environment["ANDESITE_TEST_SERVER"], let token = environment["ANDESITE_TEST_TOKEN"],
              let serverRoot = environment["ANDESITE_TEST_SERVER_ROOT"] else {
            return // No test server running.
        }
        let model = VaultModel(remembersVault: false, autosaveDelay: .seconds(60))
        let state = AppState(model: model, library: VaultLibrary(root: root))
        defer { model.cloud.disconnect() }

        // A wrong token is refused; the right one lists the server's vaults.
        do {
            try await model.cloud.connect(server: server, token: String(repeating: "f", count: 64))
            Issue.record("A wrong token was accepted")
        } catch {
            #expect(error.token != nil)
        }
        try await model.cloud.connect(server: server, token: token)
        #expect(model.cloud.isConnected)
        let name = "iOS Test \(UUID().uuidString.prefix(6))"
        try await model.sync.createRemoteVault(name, server: server, token: model.cloud.token)
        await model.cloud.refresh()
        #expect(model.cloud.vaults?.contains(name) == true)

        // Opening it makes a persistent copy in Application Support and syncs.
        await state.open(.cloud(name))
        let folder = try #require(model.vaultURL)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(CloudVaults.contains(folder))
        #expect(model.isCloudVault)
        try await until("sync to be set up") { model.sync.isConfigured }
        let first = await model.sync.syncAndWait()
        #expect(first)

        // A note written here reaches the server.
        _ = await model.createDocument(named: "From iPhone")
        let firstSync = await model.sync.syncAndWait()
        #expect(firstSync)
        let remote = URL(fileURLWithPath: serverRoot).appending(path: name)
        try await until("the note on the server", timeout: 20) {
            FileManager.default.fileExists(atPath: remote.appending(path: "From iPhone.md").path(percentEncoded: false))
        }

        // Offline: the server can't be reached, editing still works and saves.
        let configuration = try #require(model.sync.configuration)
        try model.sync.save(server: "http://127.0.0.1:9", token: nil, interval: .manual, remoteVault: name)
        model.open(try #require(id("From iPhone.md", model)))
        try await until("the note to open") { model.openDocument != nil }
        model.edit("Written offline\n")
        let saved = await model.save()
        #expect(saved)
        let offline = await model.sync.syncAndWait(timeout: .seconds(10))
        #expect(!(offline))
        #expect(model.sync.lastSyncFailed)

        // Back online: the offline edit goes up.
        try model.sync.save(server: configuration.server, token: nil, interval: .live, remoteVault: name)
        let online = await model.sync.syncAndWait()
        #expect(online)
        try await until("the offline edit on the server", timeout: 20) {
            (try? String(contentsOf: remote.appending(path: "From iPhone.md"), encoding: .utf8)) == "Written offline\n"
        }

        // A change made on the server (another device) comes down.
        try Data("Written elsewhere\n".utf8).write(to: remote.appending(path: "From Mac.md"))
        let pulledDeadline = Date().addingTimeInterval(30)
        while id("From Mac.md", model) == nil, Date() < pulledDeadline {
            _ = await model.sync.syncAndWait()
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(id("From Mac.md", model) != nil)
        #expect((try? String(contentsOf: folder.appending(path: "From Mac.md"), encoding: .utf8)) == "Written elsewhere\n")

        // Closing and reopening uses the same copy, available at once.
        await state.closeVault()
        await state.open(.cloud(name))
        #expect(model.vaultURL?.standardizedFileURL == folder.standardizedFileURL)
        #expect(id("From iPhone.md", model) != nil)
        await state.closeVault()
    }
}
