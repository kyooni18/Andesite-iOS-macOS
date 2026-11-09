import Foundation

/// A tab: a slot that shows at most one document. Opening a document from
/// the sidebar replaces what the active tab shows; "+" adds an empty tab.
struct EditorTab: Identifiable, Equatable {
    let id = UUID()
    var document: OpenDocument?
    /// Documents shown here before (most recent last) and after the current one.
    var back: [Data] = []
    var forward: [Data] = []

    var title: String { document?.title ?? "New Tab" }
    var needsSaving: Bool { document.map { $0.isDirty || $0.isMissing } ?? false }
}

/// What a new sidebar item is.
enum NewItemKind: String {
    case document, folder
}

/// A new document or folder the user is naming inline, and where it goes.
struct NewItemDraft: Equatable {
    let kind: NewItemKind
    /// Vault-relative folder, "" for the root.
    let folder: String
}
