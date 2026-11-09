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
        let model = VaultModel()
        defer { cleanUp(model) }
        model.requestOpenVault(vault)
        try await until(10, { model.indexState == .ready }, model.errorMessage ?? "")
        // More than one page (50 by default), Markdown only, sorted by path.
        #expect(model.documents.count == 122)
        #expect(model.documents.first?.path == "Note 1.md")
        #expect(!model.documents.contains { $0.path == "picture.png" })

        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.requestSelection(welcome.id)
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
        #expect(model.selection == welcome.id && model.openDocument?.title == "Hello")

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

    @Test func switchingWithUnsavedEditsAsksFirst() async throws {
        let model = try await openWelcome()
        defer { cleanUp(model) }
        let plans = try #require(model.documents.first { $0.path == "Projects/Plans.md" })
        model.openDocument?.text = "# Unsaved\n"

        model.requestSelection(plans.id)
        #expect(model.pendingAction == .select(plans.id))
        await model.resolvePendingAction(save: nil)  // Cancel
        #expect(model.openDocument?.text == "# Unsaved\n")

        model.requestSelection(plans.id)
        await model.resolvePendingAction(save: false)  // Don't Save
        #expect(model.openDocument?.path == "Projects/Plans.md")
        #expect(try read("Welcome.md") == "# Welcome\n")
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
        let model = VaultModel()
        defer { cleanUp(model) }
        let empty = root.appending(path: "Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        model.requestOpenVault(empty)
        try await until { model.indexState == .ready }
        #expect(model.documents.isEmpty)

        await model.createDocument(named: "First")
        try await until { model.openDocument?.path == "First.md" }
        #expect(try String(contentsOf: empty.appending(path: "First.md"), encoding: .utf8) == "")

        model.requestOpenVault(root.appending(path: "does-not-exist"))
        try await until { model.errorMessage != nil }
        #expect(model.vaultURL == nil && model.documents.isEmpty)
    }

    // MARK: Helpers

    private func openWelcome() async throws -> VaultModel {
        let model = VaultModel()
        model.requestOpenVault(vault)
        try await until { model.indexState == .ready }
        let welcome = try #require(model.documents.first { $0.path == "Welcome.md" })
        model.requestSelection(welcome.id)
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
