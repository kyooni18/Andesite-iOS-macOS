import Foundation
import Testing
import AndesiteCore
@testable import Andesite

/// End-to-end checks of `VaultModel` against the real backend, run inside
/// the sandboxed app with throwaway vaults in its temporary directory.
@MainActor @Suite(.serialized)
struct VaultModelTests {
    let root: URL
    let vault: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "AndesiteTests-\(UUID().uuidString)")
        vault = root.appending(path: "Vault")
        try FileManager.default.createDirectory(at: vault.appending(path: "Projects"), withIntermediateDirectories: true)
        try write("Welcome.md", "# Welcome\n")
        try write("Projects/Plans.md", "# Plans\n")
        for i in 1...120 { try write("Note \(i).md", "# Note \(i)\n") }
        try write("picture.png", "not markdown")
    }

    @Test func openEditSaveRefreshAndReopen() async throws {
        let model = VaultModel(remembersVault: false)
        defer { cleanUp(model) }
        model.requestOpenVault(vault)
        try await until(10, { model.indexState == .ready }, model.errorMessage ?? "")
        // More than one page (50 by default), Markdown only, sorted by path.
        #expect(model.documents.count == 122)
        #expect(model.documents.first?.path == "Note 1.md")
        #expect(!model.documents.contains { $0.path == "picture.png" })
        #expect(try await model.searchText("elcom", caseSensitive: false).map(\.path) == ["Welcome.md"])

        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.open(welcome.id)
        try await until { model.openDocument?.text == "# Welcome\n" }
        #expect(model.openDocument?.title == "Welcome")
        #expect(!model.hasUnsavedChanges)

        model.openDocument?.text = "# Welcome\n\nEdited in Andesite.\n"
        #expect(model.hasUnsavedChanges)
        #expect(await model.save())
        #expect(!model.hasUnsavedChanges)
        #expect(try read("Welcome.md") == "# Welcome\n\nEdited in Andesite.\n")

        // Outside edits: a new file appears; the clean open document follows.
        try write("Added.md", "# Added\n")
        try write("Welcome.md", "# Welcome\n\nEdited elsewhere.\n")
        try await until { model.documents.contains { $0.path == "Added.md" } }
        try await until { model.openDocument?.text == "# Welcome\n\nEdited elsewhere.\n" }
        #expect(!model.hasUnsavedChanges && model.openDocument?.hasConflict == false)

        // A rename keeps the selection (same document identity).
        try FileManager.default.moveItem(at: vault.appending(path: "Welcome.md"), to: vault.appending(path: "Hello.md"))
        try await until { model.openDocument?.path == "Hello.md" }
        #expect(model.openDocument?.id == welcome.id && model.openDocument?.title == "Hello")

        // Close and reopen: the saved state is still there.
        model.requestCloseVault()
        try await until { model.vaultURL == nil }
        #expect(model.documents.isEmpty && model.openDocument == nil)
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }
        #expect(model.documents.count == 123)
        let hello = try #require(model.documents.first { $0.path == "Hello.md" })
        #expect(hello.id == welcome.id)
    }

    @Test func outsideChangeWhileEditingIsAConflictThatKeepsTheEdits() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        model.openDocument?.text = "# Mine\n"
        try write("Welcome.md", "# Theirs\n")
        try await until { model.openDocument?.hasConflict == true }
        #expect(model.openDocument?.text == "# Mine\n")

        // Save refuses rather than overwrite.
        #expect(await model.save() == false)
        #expect(try read("Welcome.md") == "# Theirs\n")

        await model.overwriteWithEditorText()
        #expect(try read("Welcome.md") == "# Mine\n")
        #expect(model.openDocument?.hasConflict == false && !model.hasUnsavedChanges)
    }

    @Test func openingReplacesTheCurrentTabAndTabsKeepTheirEdits() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        let plans = try #require(model.documents.first { $0.path == "Projects/Plans.md" })
        let note = try #require(model.documents.first { $0.path == "Note 1.md" })

        // Opening from the sidebar replaces the current (clean) tab.
        model.open(plans.id)
        try await until { model.openDocument?.path == "Projects/Plans.md" }
        #expect(model.tabs.count == 1)

        // An empty tab, then a document in it; edits stay with their tab.
        model.newTab()
        #expect(model.tabs.count == 2 && model.openDocument == nil)
        model.open(note.id)
        try await until { model.openDocument?.path == "Note 1.md" }
        model.openDocument?.text = "# Unsaved\n"
        model.activateTab(number: 1)
        #expect(model.openDocument?.path == "Projects/Plans.md")
        model.activateTab(number: 9)
        #expect(model.openDocument?.text == "# Unsaved\n")

        // A document already open in a tab is switched to, not opened twice.
        model.activateTab(number: 1)
        model.open(note.id)
        #expect(model.activeTabID == model.tabs[1].id)

        // Replacing or closing a tab saves its edits first.
        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.activateTab(number: 2)
        model.open(welcome.id)
        try await until { model.openDocument?.path == "Welcome.md" }
        #expect(model.pendingAction == nil)
        #expect(try read("Note 1.md") == "# Unsaved\n")
        model.openDocument?.text = "# Welcome, edited\n"
        model.requestCloseTab()
        try await until { model.tabs.count == 1 && model.openDocument?.path == "Projects/Plans.md" }
        #expect(try read("Welcome.md") == "# Welcome, edited\n")
    }

    @Test func wikiLinksNavigateAndTabsGoBackAndForth() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }

        await model.openWikiLink("Plans#Goals|the plan")
        try await until { model.openDocument?.path == "Projects/Plans.md" }
        #expect(model.canGoBack && !model.canGoForward)

        // A link to a note that does not exist creates it.
        await model.openWikiLink("Ideas")
        try await until { model.openDocument?.path == "Ideas.md" }
        #expect(try read("Ideas.md") == "")

        model.goBack()
        try await until { model.openDocument?.path == "Projects/Plans.md" }
        model.goBack()
        try await until { model.openDocument?.path == "Welcome.md" }
        #expect(!model.canGoBack && model.canGoForward)
        model.goForward()
        try await until { model.openDocument?.path == "Projects/Plans.md" }

        // Opening something new drops the forward history.
        let note = try #require(model.documents.first { $0.path == "Note 1.md" })
        model.open(note.id)
        try await until { model.openDocument?.path == "Note 1.md" }
        #expect(!model.canGoForward)
        #expect(model.tabs.count == 1)
    }

    @Test func editsSaveThemselvesAndMovesFollowOpenTabs() async throws {
        let model = VaultModel(remembersVault: false, autosaveDelay: .milliseconds(100))
        defer { cleanUp(model) }
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }
        model.open(try #require(model.documents.first { $0.path == "Welcome.md" }).id)
        try await until { model.openDocument != nil }

        model.edit("# Typed\n")
        try await until { (try? read("Welcome.md")) == "# Typed\n" }
        #expect(!model.hasUnsavedChanges)

        await model.move("Welcome.md", to: "Moved")
        await model.move("Moved.md", intoFolder: "Projects")  // as dropped on a folder
        #expect(model.openDocument?.path == "Projects/Moved.md")
        #expect(try read("Projects/Moved.md") == "# Typed\n")
        await model.move("Projects", to: "Archive")
        // Folder moves reach the index through the watcher, so allow a moment.
        try await until { model.openDocument?.path == "Archive/Moved.md" }
    }

    @Test func conflictBlocksClosingUntilTheUserDecides() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        model.openDocument?.text = "# Mine\n"
        try write("Welcome.md", "# Theirs\n")
        try await until { model.openDocument?.hasConflict == true }
        model.requestCloseTab()
        try await until { model.pendingAction != nil }
        #expect(model.tabs.count == 1)
        await model.resolvePendingAction(save: false)  // Discard Changes
        #expect(model.tabs.count == 1 && model.openDocument == nil)  // back to one empty tab
        #expect(try read("Welcome.md") == "# Theirs\n")
    }

    @Test func documentDeletedWhileEditingCanBeRecreated() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        model.openDocument?.text = "# Keep me\n"
        try FileManager.default.removeItem(at: vault.appending(path: "Welcome.md"))
        try await until { model.openDocument?.isMissing == true }
        #expect(await model.save())
        #expect(try read("Welcome.md") == "# Keep me\n")
    }

    @Test func emptyAndInvalidVaults() async throws {
        let model = VaultModel(remembersVault: false)
        defer { cleanUp(model) }
        let empty = root.appending(path: "Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        model.requestOpenVault(empty)
        try await until { model.indexState == .ready }
        #expect(model.documents.isEmpty)

        model.beginNewItem(.folder, in: "")
        await model.commitNewItem(named: "Ideas")
        #expect(model.emptyFolders == ["Ideas"] && model.newItemDraft == nil)
        model.selectedFolder = "Ideas"  // as clicked in the sidebar
        // A new note is created at once, untitled, with its title ready to edit.
        let untitled = VaultModel.untitledName
        model.beginNewItem(.document)
        try await until { model.openDocument?.path == "Ideas/\(untitled).md" }
        #expect(model.titleFocusRequest == model.openDocument?.id)
        #expect(model.emptyFolders.isEmpty)
        model.beginNewItem(.document)  // the name is taken: numbered
        try await until { model.openDocument?.path == "Ideas/\(untitled) 1.md" }
        // Editing the title renames the file.
        await model.rename(try #require(model.openDocument?.id), to: "First")
        #expect(model.openDocument?.path == "Ideas/First.md")
        #expect(try String(contentsOf: empty.appending(path: "Ideas/First.md"), encoding: .utf8) == "")

        model.requestOpenVault(root.appending(path: "does-not-exist"))
        try await until { model.errorMessage != nil }
        #expect(model.vaultURL == nil && model.documents.isEmpty)
    }

    @Test func notesWithATagIncludeInlineAndPropertyTags() async throws {
        try write("Welcome.md", "# Welcome\nAbout #음질 things.\n")
        try write("Projects/Plans.md", "---\ntags: [음질]\n---\n# Plans\n")
        let model = try await openWelcome()
        defer { cleanUp(model) }
        // Tags are indexed in the background after the vault opens.
        var found: [String] = []
        let deadline = Date().addingTimeInterval(10)
        while found != ["Projects/Plans.md", "Welcome.md"], Date() < deadline {
            found = await model.notes(taggedWith: "음질").map(\.path).sorted()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(found == ["Projects/Plans.md", "Welcome.md"], "found \(found)")
    }

    // MARK: Inspector and graph

    @Test func inspectorFollowsTheActiveNoteItsUnsavedTextAndTheIndex() async throws {
        try write("Welcome.md", "# Welcome\n## Part\nSee [[Plans]], [[Nowhere]] and [[Plans|again]].\n")
        try write("Projects/Plans.md", "# Plans\n")
        let model = try await openWelcome(autosaveDelay: .seconds(60))
        defer { cleanUp(model) }
        let inspector = InspectorModel()
        await inspector.refresh(from: model)
        #expect(inspector.analysis.headings.map(\.title) == ["Welcome", "Part"])
        #expect(inspector.outgoing.map(\.title) == ["Plans", "Nowhere"])
        #expect(inspector.outgoing.map(\.count) == [2, 1] && inspector.outgoing[1].status == .missing)
        #expect(inspector.backlinks.isEmpty && inspector.linksLoaded)

        // Switching notes shows the other one's outline and backlinks, with the linking line.
        let plans = try #require(model.documents.first { $0.path == "Projects/Plans.md" })
        model.open(plans.id)
        try await until { model.openDocument?.id == plans.id }
        await inspector.refresh(from: model)
        #expect(inspector.documentID == plans.id)
        #expect(inspector.analysis.headings.map(\.title) == ["Plans"])
        #expect(inspector.backlinks.map(\.path) == ["Welcome.md"])
        #expect(inspector.backlinks[0].mentions.map(\.line) == [3, 3])
        #expect(inspector.backlinks[0].mentions[0].excerpt.contains("[[Plans]]"))

        // The outline follows unsaved text; backlinks follow the index.
        model.edit("# Plans\n## Unsaved part\n")
        await inspector.refresh(from: model)
        #expect(inspector.analysis.headings.map(\.title) == ["Plans", "Unsaved part"])
        try write("Note 1.md", "# Note 1\nAlso [[Plans]].\n")  // as a sync or another app would
        let generation = model.indexGeneration
        try await until { model.indexGeneration > generation && model.documents.count == 122 }
        try await until(10, { inspector.backlinks.count == 2 }, "backlinks after an outside change") {
            await inspector.refresh(from: model)
        }
        #expect(inspector.backlinks.map(\.path) == ["Note 1.md", "Welcome.md"])
        #expect(model.openDocument?.text == "# Plans\n## Unsaved part\n")  // untouched
    }

    @Test func propertyEditsKeepUnsavedTextAndStopAtConflicts() async throws {
        let model = try await openWelcome(autosaveDelay: .seconds(60))
        defer { cleanUp(model) }
        let id = try #require(model.openDocument?.id)
        model.edit("# Welcome\nunsaved\n")
        await model.setProperty("status", to: .text("draft"), of: id)
        await model.addTag("project/sub", to: id)
        await model.setProperty("due", to: .date("2026-11-10"), of: id)
        let saved = "---\nstatus: draft\ntags:\n- project/sub\ndue: 2026-11-10\n---\n# Welcome\nunsaved\n"
        #expect(try read("Welcome.md") == saved)
        #expect(model.openDocument?.isDirty == false)
        await model.renameProperty("status", to: "state", value: .text("draft"), of: id)
        await model.removeTag("project/sub", from: id)
        #expect(try read("Welcome.md") == "---\ndue: 2026-11-10\nstate: draft\n---\n# Welcome\nunsaved\n")

        // Changed elsewhere while edited here: the property change stays in
        // the editor, and the other version isn't overwritten.
        model.edit((model.openDocument?.text ?? "") + "more\n")
        try write("Welcome.md", "# Welcome\nfrom elsewhere\n")
        try await until { model.openDocument?.hasConflict == true }
        #expect(await model.editFrontmatter(of: id) { try Frontmatter.setting("state", to: .text("done"), in: $0) } == false)
        #expect(try read("Welcome.md") == "# Welcome\nfrom elsewhere\n")
        #expect(model.openDocument?.text.contains("state: done") == true)
        #expect(model.openDocument?.text.hasSuffix("unsaved\nmore\n") == true)
        await model.reloadFromVault()  // resolve it, so the vault can close
    }

    @Test func graphTabsSitBesideDocumentTabs() async throws {
        try write("Welcome.md", "# Welcome\n[[Plans]]\n")
        let model = try await openWelcome()
        defer { cleanUp(model) }
        let welcome = try #require(model.openDocument?.id)
        model.openGraph(local: true)
        #expect(model.activeTab?.graph == GraphTab(mode: .local(welcome), centerTitle: "Welcome"))
        #expect(model.openDocument == nil && model.tabs.count == 2)
        model.openGraph()
        #expect(model.activeTab?.graph?.mode == .global && model.tabs.count == 3)
        // Opening a note from a graph gives it a tab; the graph stays.
        let plans = try #require(model.documents.first { $0.path == "Projects/Plans.md" })
        model.open(plans.id)
        try await until { model.openDocument?.id == plans.id }
        #expect(model.tabs.count == 4 && model.tabs.filter { $0.graph != nil }.count == 2)
        model.openGraph()  // already open: switches to it
        #expect(model.tabs.count == 4 && model.activeTab?.graph?.mode == .global)

        let graph = try #require(try await model.graph())
        let data = GraphData(graph)
        #expect(data.nodes.count == 122)
        let local = GraphFilter().apply(to: data, center: data.index[welcome], depth: 1)
        #expect(local.nodes.map { data.nodes[Int($0)].name }.sorted() == ["Plans", "Welcome"])
    }

    @Test func graphReusesAnEmptyTabAndSupersedesAQueuedDocumentOpen() async throws {
        let model = VaultModel(remembersVault: false)
        defer { cleanUp(model) }
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }

        let firstTab = model.activeTabID
        model.openGraph()
        #expect(model.activeTabID == firstTab && model.tabs.count == 1)
        #expect(model.activeTab?.graph?.mode == .global)

        model.requestCloseTab()
        try await until { model.activeTab?.graph == nil }
        let replacementTab = model.activeTabID
        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.open(welcome.id)  // queued; must not replace the newer graph
        model.openGraph()
        #expect(model.activeTabID == replacementTab && model.tabs.count == 1)
        _ = try await model.graph()  // let queued work on both actors run
        await Task.yield()
        #expect(model.openDocument == nil && model.activeTab?.graph?.mode == .global)
        #expect(model.errorMessage == nil)

        // Prefer an existing graph over creating a duplicate, even from a
        // deliberately added empty tab. Do not remove that user's tab.
        model.newTab()
        let blank = model.activeTabID
        model.openGraph()
        #expect(model.activeTabID == replacementTab && model.tabs.count == 2)
        #expect(model.tabs.first { $0.id == blank }?.graph == nil)
    }

    // MARK: Helpers

    /// Saving a note keeps the embed fingerprint: a new one makes the
    /// editor restyle and lay out the whole note again (after every pause
    /// in typing, as it once did). Attachments still change it.
    @Test func savingANoteKeepsTheEmbedFingerprint() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        let before = model.embedResolver(from: "Welcome.md")
        #expect(before.resolve("picture.png")?.lastPathComponent == "picture.png")
        model.openDocument?.text = "# Welcome\n\nTyping.\n"
        #expect(await model.save())
        #expect(model.embedResolver(from: "Welcome.md").fingerprint == before.fingerprint)

        try write("diagram.png", "not markdown either")
        try await until { model.files.contains { $0.path == "diagram.png" } }
        #expect(model.embedResolver(from: "Welcome.md").fingerprint != before.fingerprint)
    }

    private func openWelcome(autosaveDelay: Duration = .milliseconds(800)) async throws -> VaultModel {
        let model = VaultModel(remembersVault: false, autosaveDelay: autosaveDelay)
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }
        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.open(welcome.id)
        try await until { model.openDocument?.path == "Welcome.md" }
        return model
    }

    private func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: vault.appending(path: path))
    }

    @Test func settingsAndOpenFoldersAreKeptInTheVault() async throws {
        let other = root.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("# Other\n".utf8).write(to: other.appending(path: "Other.md"))
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "accentColor")
        defer { defaults.set(saved, forKey: "accentColor") }

        let model = VaultModel(remembersVault: false)
        defer { cleanUp(model) }
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }
        defaults.set("green", forKey: "accentColor")
        model.sidebar.expandedFolders = ["Projects/"]
        // Another vault keeps its own value; reopening brings each back.
        model.requestOpenVault(other)
        try await until { model.indexState == .ready && model.vaultName == "Other" }
        #expect(FileManager.default.fileExists(atPath: other.appending(path: ".andesite/settings.json").path))
        defaults.set("pink", forKey: "accentColor")
        #expect(model.sidebar.expandedFolders.isEmpty)
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready && model.vaultName == "Vault" }
        #expect(defaults.string(forKey: "accentColor") == "green")
        #expect(model.sidebar.expandedFolders == ["Projects/"])
        model.requestOpenVault(other)
        try await until { model.indexState == .ready && model.vaultName == "Other" }
        #expect(defaults.string(forKey: "accentColor") == "pink")
        // Hidden: never indexed as a note or file.
        #expect(!model.files.contains { $0.path.hasPrefix(".andesite") })
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: vault.appending(path: path), encoding: .utf8)
    }

    private func cleanUp(_ model: VaultModel) {
        model.requestCloseVault()
        try? FileManager.default.removeItem(at: root)
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool,
                       _ context: @autoclosure () -> String = "",
                       sourceLocation: SourceLocation = #_sourceLocation,
                       between: () async -> Void = {}) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            await between()
            guard Date() < deadline else {
                Issue.record("Timed out waiting for condition \(context())", sourceLocation: sourceLocation)
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

@Suite struct WikiLinkResolverTests {
    let paths = ["Welcome.md", "Projects/Plan.md", "Archive/Plan.md", "Projects/Deep/Notes.md", "image.png"]

    @Test func resolvesLikeObsidian() {
        #expect(WikiLinkResolver.resolve("welcome", in: paths, from: nil) == "Welcome.md")
        #expect(WikiLinkResolver.resolve("Welcome.md#Intro|hi", in: paths, from: nil) == "Welcome.md")
        // Same folder as the linking note wins, then the shortest path.
        #expect(WikiLinkResolver.resolve("Plan", in: paths, from: "Archive/X.md") == "Archive/Plan.md")
        #expect(WikiLinkResolver.resolve("Plan", in: paths, from: "Welcome.md") == "Archive/Plan.md")
        #expect(WikiLinkResolver.resolve("Deep/Notes", in: paths, from: nil) == "Projects/Deep/Notes.md")
        #expect(WikiLinkResolver.resolve("Missing", in: paths, from: nil) == nil)
        #expect(WikiLinkResolver.resolve("#Heading", in: paths, from: nil) == nil)
    }
}

@Suite struct SyncCredentialsTests {
    /// Tokens go to the data-protection keychain, which doesn't ask for the
    /// login password when the app is rebuilt.
    @Test func tokensRoundTripInTheDataProtectionKeychain() throws {
        let account = "test-\(UUID().uuidString)"
        defer { SyncCredentials.removeToken(for: account) }
        try SyncCredentials.setToken(String(repeating: "ab", count: 32), for: account)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "Andesite Sync",
                                    kSecAttrAccount as String: account,
                                    kSecUseDataProtectionKeychain as String: true]
        #expect(SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess)
        #expect(SyncCredentials.token(for: account) == String(repeating: "ab", count: 32))
        SyncCredentials.removeToken(for: account)
        #expect(SyncCredentials.token(for: account) == nil)
    }
}
