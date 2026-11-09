import SwiftUI

/// The sidebar: its header row beside the window controls, the Files or
/// Search view, and the vault bar at the bottom.
struct DocumentSidebar: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void
    let toggleSidebar: () -> Void
    @State private var mode: SidebarMode = .files

    var body: some View {
        VStack(spacing: 0) {
            SidebarHeader(mode: $mode, toggleSidebar: toggleSidebar)
                .padding(.leading, 3)
            Group {
                switch mode {
                case .files:
                    VStack(spacing: 0) {
                        SidebarActions()
                        Divider()
                        DocumentTreeView(present: present)
                            .overlay { SidebarStatusView() }
                    }
                case .search:
                    SearchSidebar()
                }
            }
            .transition(.opacity)
            .id(mode)
            .animation(.easeInOut(duration: 0.15), value: mode)
            Divider()
            VaultBar()
        }
        // A clicked tag shows its notes in the search view.
        .onChange(of: model.tagFilter) { _, tag in if tag != nil { mode = .search } }
    }
}
