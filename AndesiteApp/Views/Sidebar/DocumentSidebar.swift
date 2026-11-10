import SwiftUI

/// The sidebar: its header row beside the window controls, the Files,
/// Search or Bookmarks view, and the vault bar at the bottom.
struct DocumentSidebar: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void
    let toggleSidebar: () -> Void
    #if DEBUG
    /// `-debug.sidebarMode search`, for window snapshots.
    @State private var mode = SidebarMode(rawValue: UserDefaults.standard.string(forKey: "debug.sidebarMode") ?? "") ?? .files
    #else
    @State private var mode: SidebarMode = .files
    #endif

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
                case .bookmarks:
                    BookmarksSidebar()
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
        // An opened folder or search bookmark shows it in the tree or the search.
        .onChange(of: model.bookmarks.sidebarRequest) { _, request in
            switch request {
            case .files: mode = .files
            case .search: mode = .search
            case nil: break
            }
            model.bookmarks.sidebarRequest = nil
        }
        .bookmarkPrompts()
    }
}
