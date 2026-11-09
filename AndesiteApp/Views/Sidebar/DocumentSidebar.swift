import SwiftUI

/// The sidebar: file actions on top, the vault's folder tree, and the vault
/// bar at the bottom.
struct DocumentSidebar: View {
    let present: (SidebarSheet) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SidebarActions()
            Divider()
            DocumentTreeView(present: present)
                .overlay { SidebarStatusView() }
            Divider()
            VaultBar()
        }
        .toolbar(removing: .sidebarToggle)
    }
}
