import SwiftUI

/// The row of file actions above the tree. New items appear inline in the
/// active document's folder (or the vault root).
struct SidebarActions: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            PlainIconButton(systemImage: "square.and.pencil", help: "New Document (⌘N)") {
                model.beginNewItem(.document)
            }
            PlainIconButton(systemImage: "folder.badge.plus", help: "New Folder") {
                model.beginNewItem(.folder)
            }
            Spacer(minLength: 0)
            TreeOptionsMenu()
        }
        .disabled(model.vaultURL == nil)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(height: 40)
    }
}
