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
    @FocusState private var focusedControl: Control?

    private enum Control: Hashable { case select, close }
    private var showsCloseButton: Bool { isActive || isHovering || focusedControl != nil }

    var body: some View {
        // Selection and closing are sibling buttons, never nested controls.
        ZStack(alignment: .trailing) {
            selectionButton
            closeButton
                .padding(.trailing, TabShape.flare + 3)
        }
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
        .overlay {
            if focusedControl == .select {
                TabShape().stroke(Color.accentColor, lineWidth: 2)
                    .padding(1)
                    .allowsHitTesting(false)
            }
        }
        // Neighbouring tabs overlap by their flares.
        .padding(.horizontal, -TabShape.flare / 2)
        .contentShape(TabShape())
        .zIndex(isActive ? 1 : 0)
        .onHover { isHovering = $0 }
        // Hover fill and close button ease in rather than flicker.
        .animation(.easeOut(duration: 0.12), value: isHovering)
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

    private var selectionButton: some View {
        Button { model.activateTab(tab.id) } label: {
            HStack(spacing: 4) {
                Group {
                    if tab.graph != nil {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                    } else {
                        Text(tab.title)
                    }
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Reserve space for the separate close button, without an
                // invisible control intercepting clicks on inactive tabs.
                Color.clear.frame(width: 18, height: 18)
            }
            .padding(.leading, TabShape.flare + 9)
            .padding(.trailing, TabShape.flare + 3)
            .frame(width: tab.graph == nil ? 200 : 64, height: Self.height)
            .contentShape(TabShape())
        }
        .buttonStyle(.plain)
        .focused($focusedControl, equals: .select)
        .accessibilityLabel(Text(tab.title))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Shown on active tabs and when a tab is hovered or keyboard-focused.
    private var closeButton: some View {
        Button {
            model.requestCloseTab(tab.id)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(isHovering ? 0.08 : 0)))
                .overlay {
                    Circle().strokeBorder(focusedControl == .close ? Color.accentColor : .clear, lineWidth: 2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focusedControl, equals: .close)
        .opacity(showsCloseButton ? 1 : 0)
        .disabled(!showsCloseButton)
        .allowsHitTesting(showsCloseButton)
        .accessibilityHidden(!showsCloseButton)
        .accessibilityLabel(Text("Close Tab"))
        .help("Close Tab (⌘W)")
    }
}
