import SwiftUI

/// The sidebar's top row, level with the window controls:
/// [window controls] [Files / Search] … [sidebar toggle].
struct SidebarHeader: View {
    /// Room for the close, minimize and zoom buttons.
    static let windowControlsWidth: CGFloat = 78
    static let height: CGFloat = 52

    @Binding var mode: SidebarMode
    let toggleSidebar: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SidebarModePicker(mode: $mode)
            Spacer(minLength: 0)
            PlainIconButton(systemImage: "sidebar.left", help: "Hide Sidebar", action: toggleSidebar)
        }
        .padding(.leading, Self.windowControlsWidth)
        .padding(.trailing, 8)
        .frame(height: Self.height)
    }
}
