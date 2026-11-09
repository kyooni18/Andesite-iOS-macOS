import Foundation

/// A tab: a slot that shows at most one document. Opening a document from
/// the sidebar replaces what the active tab shows; "+" adds an empty tab.
struct EditorTab: Identifiable, Equatable {
    let id = UUID()
    var document: OpenDocument?

    var title: String { document?.title ?? "New Tab" }
    var needsSaving: Bool { document.map { $0.isDirty || $0.isMissing } ?? false }
}
