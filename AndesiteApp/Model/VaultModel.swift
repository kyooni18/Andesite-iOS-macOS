import Foundation
import Observation
import AndesiteCore

/// App state for one open vault: the document list, the open document and
/// its unsaved edits. All backend calls run off the main actor; results are
/// applied here only if they still belong to the current vault session.
@MainActor @Observable
final class VaultModel {
    enum IndexState { case none, indexing, ready }

    /// Something the user asked for that would discard unsaved edits.
    enum PendingAction: Equatable {
        case select(Data?)
        case openVault(URL)
        case closeVault
    }

    private(set) var vaultURL: URL?
    private(set) var documents: [IndexedDocument] = []
    private(set) var indexState: IndexState = .none
    private(set) var isOpening = false
    private(set) var isSaving = false
    private(set) var selection: Data?
    var openDocument: OpenDocument?
    /// Waiting for Save / Don't Save / Cancel.
    var pendingAction: PendingAction?
    var errorMessage: String?

    @ObservationIgnored private var vault: Vault?
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var isAccessingScope = false
    @ObservationIgnored private var isReloading = false
    @ObservationIgnored private var reloadAgain = false
    @ObservationIgnored private var loadToken = UUID()

    var vaultName: String? { vaultURL?.lastPathComponent }
    var hasUnsavedChanges: Bool { openDocument?.isDirty ?? false }

    // MARK: Requests that may need to resolve unsaved changes first

    func requestSelection(_ id: Data?) {
        guard id != selection else { return }
        perform(.select(id))
    }

    func requestOpenVault(_ url: URL) { perform(.openVault(url)) }
    func requestCloseVault() { perform(.closeVault) }

    /// Save (true), discard (false) or cancel (nil) the pending action.
    func resolvePendingAction(save: Bool?) async {
        guard let action = pendingAction else { return }
        pendingAction = nil
        guard let save else { return }
        if save {
            guard await self.save() else { return }
        } else {
            openDocument = nil
        }
        await run(action)
    }

    private func perform(_ action: PendingAction) {
        if hasUnsavedChanges {
            pendingAction = action
        } else {
            Task { await run(action) }
        }
    }

    private func run(_ action: PendingAction) async {
        switch action {
        case .select(let id): await select(id)
        case .openVault(let url): await openVault(at: url)
        case .closeVault: await closeVault(forget: true)
        }
    }

    // MARK: Vault lifecycle

    func restoreLastVault() async {
        guard vault == nil, let url = VaultBookmark.restore() else { return }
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

        let onEvent: @Sendable (VaultEvent) -> Void = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.session == session else { return }
                await self.reloadDocuments()
            }
        }
        // The backend wants a canonical absolute path: no symlinks, no trailing slash.
        var path = url.resolvingSymlinksInPath().path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        do {
            let vault = try await Task.detached {
                try Vault(at: path, options: Vault.Options(onEvent: onEvent))
            }.value
            guard self.session == session else {
                await Self.close(vault)
                return
            }
            self.vault = vault
            VaultBookmark.remember(url)
            await reloadDocuments()
        } catch {
            guard self.session == session else { return }
            await closeVault(forget: true)
            errorMessage = "“\(url.lastPathComponent)” could not be opened as a vault. \(Self.describe(error))"
        }
    }

    /// Closes the backend session and releases folder access.
    private func closeVault(forget: Bool) async {
        let vault = self.vault
        self.vault = nil
        session = nil
        documents = []
        selection = nil
        openDocument = nil
        indexState = .none
        isOpening = false
        if isAccessingScope { vaultURL?.stopAccessingSecurityScopedResource() }
        isAccessingScope = false
        vaultURL = nil
        if forget { VaultBookmark.forget() }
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
        defer { isReloading = false }
        repeat {
            reloadAgain = false
            do {
                let all = try await Self.allDocuments(in: vault)
                guard self.session == session else { return }
                documents = all
                indexState = .ready
                await reconcileOpenDocument()
            } catch VaultRuntimeError.indexNotReady {
                // The watcher reports `.indexReady` when the first scan ends.
                indexState = .indexing
            } catch {
                guard self.session == session else { return }
                errorMessage = "The document list could not be loaded. \(Self.describe(error))"
            }
        } while reloadAgain && self.session == session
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

    /// Brings the open document in line with a refreshed list: follows
    /// renames, picks up outside edits, and flags deletions and conflicts.
    private func reconcileOpenDocument() async {
        guard let vault, let current = openDocument else { return }
        guard let entry = documents.first(where: { $0.id == current.id }) else {
            if current.isDirty {
                openDocument?.isMissing = true
            } else {
                openDocument = nil
                selection = nil
            }
            return
        }
        openDocument?.path = entry.path
        openDocument?.title = entry.displayTitle
        openDocument?.isMissing = false
        guard entry.revisionID != current.revision else { return }
        // The list may predate our own save; confirm against the current head.
        guard let (head, content) = try? await vault.read(entry.path),
              openDocument?.id == current.id, head.revisionID != openDocument?.revision else { return }
        if openDocument?.isDirty == true {
            openDocument?.hasConflict = true
        } else {
            openDocument = OpenDocument(head, text: Self.text(content))
        }
    }

    // MARK: Opening documents

    private func select(_ id: Data?) async {
        selection = id
        guard let vault, let id, let entry = documents.first(where: { $0.id == id }) else {
            openDocument = nil
            return
        }
        let token = UUID()
        loadToken = token
        do {
            let (document, content) = try await vault.read(entry.path)
            guard loadToken == token, selection == id else { return }
            openDocument = OpenDocument(document, text: Self.text(content))
        } catch {
            guard loadToken == token else { return }
            openDocument = nil
            selection = nil
            errorMessage = "“\(entry.displayTitle)” could not be opened. \(Self.describe(error))"
            await reloadDocuments()
        }
    }

    // MARK: Saving

    /// Saves the open document if the vault still holds the revision it was
    /// based on. Returns false, keeping the edits, if it did not save.
    @discardableResult
    func save() async -> Bool {
        guard let vault, let document = openDocument else { return true }
        guard document.isDirty || document.isMissing else { return true }
        guard !document.hasConflict else { return false }
        isSaving = true
        defer { isSaving = false }
        let text = document.text
        do {
            let saved = document.isMissing
                ? try await vault.create(document.path, text)
                : try await vault.update(document.path, text, revision: document.revision)
            markSaved(saved, text: text, of: document.id)
            await reloadDocuments()
            return true
        } catch VaultError.conflict {
            if openDocument?.id == document.id { openDocument?.hasConflict = true }
        } catch VaultError.notFound {
            if openDocument?.id == document.id { openDocument?.isMissing = true }
            errorMessage = "“\(document.title)” no longer exists. Save again to recreate it."
        } catch {
            errorMessage = "“\(document.title)” could not be saved. \(Self.describe(error))"
        }
        return false
    }

    /// Resolves a conflict by saving the editor's text over the current revision.
    func overwriteWithEditorText() async {
        guard let vault, let document = openDocument else { return }
        do {
            let head = try await vault.document(document.path)
            let saved = try await vault.update(document.path, document.text, revision: head.revisionID)
            markSaved(saved, text: document.text, of: document.id)
            openDocument?.hasConflict = false
            await reloadDocuments()
        } catch {
            errorMessage = "“\(document.title)” could not be saved. \(Self.describe(error))"
        }
    }

    /// Resolves a conflict by discarding the editor's text.
    func reloadFromVault() async {
        guard let vault, let document = openDocument else { return }
        do {
            let (head, content) = try await vault.read(document.path)
            guard openDocument?.id == document.id else { return }
            openDocument = OpenDocument(head, text: Self.text(content))
        } catch {
            errorMessage = "“\(document.title)” could not be reloaded. \(Self.describe(error))"
        }
    }

    private func markSaved(_ saved: IndexedDocument, text: String, of id: Data) {
        guard openDocument?.id == id else { return }
        openDocument?.revision = saved.revisionID
        openDocument?.savedText = text
        openDocument?.isMissing = false
    }

    // MARK: Creating documents

    /// Creates an empty note at the vault root (or `name` as a relative
    /// path) and opens it.
    func createDocument(named name: String) async {
        guard let vault else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let path = trimmed.lowercased().hasSuffix(".md") ? trimmed : trimmed + ".md"
        do {
            let created = try await vault.create(path, "")
            await reloadDocuments()
            perform(.select(created.id))
        } catch VaultError.alreadyExists {
            errorMessage = "A document named “\(path)” already exists."
        } catch {
            errorMessage = "“\(path)” could not be created. \(Self.describe(error))"
        }
    }

    // MARK: Helpers

    private nonisolated static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    private nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case let error as VaultError: return error.description.prefix(1).uppercased() + error.description.dropFirst() + "."
        case ProcessLockError.unavailable: return "It is already open in another window or app."
        case VaultOpenError.stateHistoryRequiresMigration: return "The folder was moved or copied from another vault."
        default: return "(\(String(describing: error)))"
        }
    }
}
