import Foundation

/// A tab: a slot that shows at most one document. Opening a document from
/// the sidebar replaces what the active tab shows; "+" adds an empty tab.
struct EditorTab: Identifiable, Equatable {
    let id = UUID()
    var document: OpenDocument?
    /// Set instead of `document` when the tab shows a graph.
    var graph: GraphTab?
    /// Documents shown here before (most recent last) and after the current one.
    var back: [Data] = []
    var forward: [Data] = []

    var title: String { document?.title ?? graph?.title ?? String(localized: "New Tab") }
    var needsSaving: Bool { document.map { $0.isDirty || $0.isMissing } ?? false }
}

/// What a graph tab shows: the whole vault, or one note's neighbourhood.
struct GraphTab: Equatable {
    enum Mode: Equatable, Hashable {
        case global
        /// Centred on a note (by document ID, so it survives renames).
        case local(Data)
    }

    var mode: Mode
    /// The centre note's title when the tab was opened.
    var centerTitle: String?

    var title: String {
        switch mode {
        case .global: String(localized: "Graph")
        case .local: String(localized: "Graph: \(centerTitle ?? String(localized: "Note"))")
        }
    }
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
