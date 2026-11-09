import SwiftUI

/// One tab: its document's title and a close button. The active tab is the
/// highlighted one. Edits save themselves, so there is no unsaved marker.
struct TabItem: View {
    @Environment(VaultModel.self) private var model
    let tab: EditorTab
    let number: Int
    let isActive: Bool
    @State private var isHovering = false

    private let shape = RoundedRectangle(cornerRadius: 7)

    var body: some View {
        HStack(spacing: 8) {
            Text(tab.title)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            closeOrDirtyMark
        }
        .padding(.horizontal, 12)
        .frame(width: 180, height: 28)
        .background(shape.fill(background))
        .contentShape(shape)
        .onTapGesture { model.activateTab(tab.id) }
        .onHover { isHovering = $0 }
        .help(number <= 9 ? "\(tab.document?.path ?? tab.title)  ⌘\(number)" : tab.document?.path ?? tab.title)
    }

    private var background: Color {
        if isActive { return Color.primary.opacity(0.1) }
        return isHovering ? Color.primary.opacity(0.05) : .clear
    }

    /// The close button, on hover or on the active tab.
    @ViewBuilder private var closeOrDirtyMark: some View {
        ZStack {
            if isHovering || isActive {
                Button {
                    model.requestCloseTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close Tab (⌘W)")
            }
        }
        .frame(width: 16, height: 16)
    }
}
