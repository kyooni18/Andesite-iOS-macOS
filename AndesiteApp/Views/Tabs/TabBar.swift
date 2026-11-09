import SwiftUI

/// The tab strip across the top of the editor column, level with the
/// window controls: the tabs sitting on the strip's bottom edge, a button
/// for an empty tab, and at the right end a menu of all tabs.
struct TabBar: View {

    @Environment(VaultModel.self) private var model
    /// Set only while the sidebar is hidden, so it can be shown again.
    let showSidebar: (() -> Void)?
    /// Set only while the inspector is hidden.
    let showInspector: (() -> Void)?

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if let showSidebar {
                PlainIconButton(systemImage: "sidebar.left", help: "Show Sidebar", action: showSidebar)
                    .frame(height: TabItem.height)
                    .padding(.leading, TitleRow.controlsWidth)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                        TabItem(tab: tab, number: index + 1, isActive: tab.id == model.activeTabID)
                    }
                    PlainIconButton(systemImage: "plus", help: "New Tab (⌘T)", action: model.newTab)
                        .frame(height: TabItem.height)
                        .padding(.leading, 2)
                }
                .padding(.leading, 4)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            PlainIconButton(systemImage: "point.3.connected.trianglepath.dotted", help: "Open Graph (⌥⌘G)") {
                model.openGraph()
            }
            .frame(height: TabItem.height)
            .disabled(model.vaultURL == nil)
            TabListMenu()
                .frame(height: TabItem.height)
                .padding(.trailing, showInspector == nil ? 8 : 0)
            if let showInspector {
                PlainIconButton(systemImage: "sidebar.right", help: "Show Inspector (⌥⌘I)", action: showInspector)
                    .frame(height: TabItem.height)
                    .padding(.trailing, 8)
            }
        }
        .frame(height: TitleRow.height, alignment: .bottom)
        .background(alignment: .bottom) {
            // The strip's bottom edge; the active tab covers it to join the editor.
            Divider()
        }
        // A tone of its own, so the active tab (the editor's colour) stands out.
        .background(Color.primary.opacity(0.045))
    }
}

/// Lists every tab; choosing one switches to it.
private struct TabListMenu: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            ForEach(model.tabs) { tab in
                Button {
                    model.activateTab(tab.id)
                } label: {
                    if tab.id == model.activeTabID {
                        Label(tab.title, systemImage: "checkmark")
                    } else {
                        Text(tab.title)
                    }
                }
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("All Tabs")
    }
}
