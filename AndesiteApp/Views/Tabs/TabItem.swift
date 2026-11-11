import SwiftUI

/// One tab: its title and a close button, standing on the strip's bottom
/// edge in a `TabShape`. The active tab takes the editor's background with
/// a hairline outline and opens into the editor. Edits save themselves, so
/// there is no unsaved marker.
struct TabItem: View {
    static let height: CGFloat = TitleRow.tabHeight

    @Environment(VaultModel.self) private var model
    let tab: EditorTab
    let number: Int
    let isActive: Bool
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if tab.graph != nil {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .accessibilityLabel(Text(tab.title))
                } else {
                    Text(tab.title)
                }
            }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            closeButton
        }
        .padding(.leading, TabShape.flare + 9)
        .padding(.trailing, TabShape.flare + 3)
        .frame(width: tab.graph == nil ? 200 : 64, height: Self.height)
        .background {
            if isActive {
                TabShape().fill(Color(nsColor: .textBackgroundColor))
                    .overlay(TabShape(closed: false).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
            } else if isHovering {
                TabShape().fill(Color.primary.opacity(0.05))
            } else {
                // A hairline between inactive tabs, so each reads as one.
                Rectangle().fill(Color(nsColor: .separatorColor))
                    .frame(width: 1, height: 14)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, TabShape.flare)
            }
        }
        // Neighbouring tabs overlap by their flares.
        .padding(.horizontal, -TabShape.flare / 2)
        .contentShape(TabShape())
        .zIndex(isActive ? 1 : 0)
        .onTapGesture { model.activateTab(tab.id) }
        .onHover { isHovering = $0 }
        .contextMenu {
            if model.canBookmark(tab) {
                Button(model.isBookmarked(tab) ? "Remove Bookmark" : "Bookmark") { model.toggleBookmark(for: tab) }
                Divider()
            }
            Button("Close Tab") { model.requestCloseTab(tab.id) }
            Button("Close Other Tabs") {
                for other in model.tabs where other.id != tab.id { model.requestCloseTab(other.id) }
            }
            .disabled(model.tabs.count < 2)
        }
        .help(number <= 9 ? "\(tab.document?.path ?? tab.title)  ⌘\(number)" : tab.document?.path ?? tab.title)
    }

    /// Shown on the active tab, and on others while hovered.
    private var closeButton: some View {
        Button {
            model.requestCloseTab(tab.id)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(isHovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isActive || isHovering ? 1 : 0)
        .help("Close Tab (⌘W)")
    }
}
