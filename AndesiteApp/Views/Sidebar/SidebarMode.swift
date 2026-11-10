import SwiftUI

/// What the sidebar shows.
enum SidebarMode: String, CaseIterable {
    case files, search, bookmarks

    var systemImage: String {
        switch self {
        case .files: "folder"
        case .search: "magnifyingglass"
        case .bookmarks: "bookmark"
        }
    }

    var help: String {
        switch self {
        case .files: String(localized: "Files")
        case .search: String(localized: "Search")
        case .bookmarks: String(localized: "Bookmarks")
        }
    }
}

/// The Files / Search / Bookmarks switch beside the window controls.
struct SidebarModePicker: View {
    @Binding var mode: SidebarMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SidebarMode.allCases, id: \.self) { option in
                ModeButton(option: option, isSelected: mode == option) { mode = option }
            }
        }
    }

    private struct ModeButton: View {
        let option: SidebarMode
        let isSelected: Bool
        let action: () -> Void
        @State private var isHovering = false

        var body: some View {
            Button(action: action) {
                Image(systemName: option.systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 28, height: 24)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color.primary.opacity(isSelected ? 0.1 : isHovering ? 0.06 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(option.help)
            .accessibilityLabel(option.help)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}
