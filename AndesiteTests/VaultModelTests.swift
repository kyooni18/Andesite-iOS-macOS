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

    // MARK: Helpers

    private func openWelcome() async throws -> VaultModel {
        let model = VaultModel(remembersVault: false)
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

    private func read(_ path: String) throws -> String {
        try String(contentsOf: vault.appending(path: path), encoding: .utf8)
    }

    private func cleanUp(_ model: VaultModel) {
        model.requestCloseVault()
        try? FileManager.default.removeItem(at: root)
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool,
                       _ context: @autoclosure () -> String = "",
                       sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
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
