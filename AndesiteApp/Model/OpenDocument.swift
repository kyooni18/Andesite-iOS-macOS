import Foundation
import AndesiteCore

/// The document shown in the editor: its text, the revision that text was
/// based on, and how it relates to what the vault currently holds.
struct OpenDocument: Equatable {
    /// Stable backend identity; survives renames.
    let id: Data
    var path: String
    var title: String
    /// The revision `savedText` was read from or last saved as.
    var revision: Data
    var text: String
    var savedText: String
    /// The vault holds a newer revision than `revision` while there are
    /// unsaved edits. Nothing is overwritten until the user decides.
    var hasConflict = false
    /// The file was deleted or moved away outside the app.
    var isMissing = false

    init(_ document: IndexedDocument, text: String) {
        id = document.id
        path = document.path
        title = document.displayTitle
        revision = document.revisionID
        self.text = text
        savedText = text
    }

    var isDirty: Bool { text != savedText }
}

extension IndexedDocument {
    /// The file name without its `.md` extension.
    var displayTitle: String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    /// The containing folder, or nil at the vault root.
    var folder: String? {
        let parts = path.split(separator: "/")
        return parts.count > 1 ? parts.dropLast().joined(separator: "/") : nil
    }
}
