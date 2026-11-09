import SwiftUI

/// Shown when the document changed in the vault while it had unsaved edits.
/// Nothing is overwritten until the user picks a version.
struct ConflictBanner: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        EditorBanner(systemImage: "exclamationmark.triangle.fill", tint: .orange,
                     message: "This document changed outside Andesite. Your edits are kept here until you choose.") {
            Button("Use Version on Disk") { Task { await model.reloadFromVault() } }
            Button("Keep My Edits") { Task { await model.overwriteWithEditorText() } }
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Shown when the open document was deleted or moved away outside the app.
struct MissingDocumentBanner: View {
    var body: some View {
        EditorBanner(systemImage: "questionmark.folder.fill", tint: .secondary,
                     message: "This document was removed from the vault. Save to recreate it.") {
            EmptyView()
        }
    }
}
