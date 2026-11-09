import SwiftUI

/// What the sidebar shows.
enum SidebarMode: String, CaseIterable {
    case files, search

    var systemImage: String {
        switch self {
        case .files: "folder"
        case .search: "magnifyingglass"
        }
    }

    var help: String {
        switch self {
        case .files: String(localized: "Files")
        case .search: String(localized: "Search")
        }
    }
}

/// The Files / Search switch beside the window controls.
struct SidebarModePicker: View {
    @Binding var mode: SidebarMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SidebarMode.allCases, id: \.self) { option in
                Button {
                    mode = option
                } label: {
                    Image(systemName: option.systemImage)
                        .font(.system(size: 13))
                        .foregroundStyle(mode == option ? .primary : .secondary)
                        .frame(width: 28, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5)
                            .fill(Color.primary.opacity(mode == option ? 0.1 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(option.help)
            }
        }
    }
}
