import SwiftUI

/// The row of file actions above the tree. New items go into the active
/// document's folder (or the vault root).
struct SidebarActions: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void

    var body: some View {
        HStack(spacing: 2) {
            PlainIconButton(systemImage: "square.and.pencil", help: "New Document (⌘N)") {
                present(.create(.document, folder: model.currentFolder))
            }
            PlainIconButton(systemImage: "folder.badge.plus", help: "New Folder") {
                present(.create(.folder, folder: model.currentFolder))
            }
            Spacer(minLength: 0)
        }
        .disabled(model.vaultURL == nil)
        .padding(.horizontal, 10)
        .frame(height: 34)
    }
}
