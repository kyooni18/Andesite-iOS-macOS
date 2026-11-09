import SwiftUI

/// Saves the open document; disabled when there is nothing to save.
struct SaveButton: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        Button {
            Task { await model.save() }
        } label: {
            Label("Save", systemImage: "square.and.arrow.down")
        }
        .help("Save (⌘S)")
        .disabled(model.isSaving || !(model.hasUnsavedChanges || model.openDocument?.isMissing == true))
    }
}
