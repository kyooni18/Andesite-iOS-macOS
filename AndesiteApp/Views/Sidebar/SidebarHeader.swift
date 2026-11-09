import SwiftUI

/// The sidebar's top row, level with the window controls:
/// [window controls] [Files / Search] … [sidebar toggle].
struct SidebarHeader: View {

    @Binding var mode: SidebarMode
    let toggleSidebar: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SidebarModePicker(mode: $mode)
            Spacer(minLength: 0)
            PlainIconButton(systemImage: "sidebar.left", help: "Hide Sidebar", action: toggleSidebar)
        }
        .padding(.leading, TitleRow.controlsWidth)
        .padding(.trailing, 8)
        // Centre the buttons on the shared line (below the row's middle).
        .padding(.top, 2 * TitleRow.centerY - TitleRow.height)
        .frame(height: TitleRow.height)
    }
}
