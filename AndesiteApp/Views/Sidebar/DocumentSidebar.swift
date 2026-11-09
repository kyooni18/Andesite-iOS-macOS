import SwiftUI

/// The sidebar: its header row beside the window controls, the Files or
/// Search view, and the vault bar at the bottom.
struct DocumentSidebar: View {
    let present: (SidebarSheet) -> Void
    let toggleSidebar: () -> Void
    @State private var mode: SidebarMode = .files

    var body: some View {
        VStack(spacing: 0) {
            SidebarHeader(mode: $mode, toggleSidebar: toggleSidebar)
                .padding(.leading, 3)
            Divider()
            switch mode {
            case .files:
                SidebarActions()
                Divider()
                DocumentTreeView(present: present)
                    .overlay { SidebarStatusView() }
            case .search:
                SearchSidebar()
            }
            Divider()
            VaultBar()
        }
        // The header takes the title-bar row itself.
        .ignoresSafeArea(edges: .top)
        .toolbar(removing: .sidebarToggle)
    }
}
