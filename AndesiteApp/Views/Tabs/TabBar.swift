import SwiftUI

/// Persistent workspace chrome, level with the window controls: history,
/// tabs, new-tab and graph actions, and the tab list and inspector controls.
struct TabBar: View {
    private static let newTabID = "new-tab"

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
            HistoryButtons()
                .frame(height: TabItem.height)
                .padding(.horizontal, 4)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                            TabItem(tab: tab, number: index + 1, isActive: tab.id == model.activeTabID)
                                .id(tab.id)
                        }
                        PlainIconButton(systemImage: "plus", help: "New Tab (⌘T)", action: model.newTab)
                            .frame(height: TabItem.height)
                            .padding(.leading, 2)
                            .id(Self.newTabID)
                    }
                    .padding(.leading, 4)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                // With more tabs than fit, the active one is never left cut off.
                .onChange(of: model.activeTabID, initial: true) { reveal(with: proxy) }
                .onChange(of: model.tabs.count) { reveal(with: proxy) }
            }
            PlainIconButton(systemImage: "point.3.connected.trianglepath.dotted", help: "Open Graph (⌥⌘G)") {
                model.openGraph()
            }
            .frame(height: TabItem.height)
            .disabled(model.vaultURL == nil)
            TabListMenu()
                .frame(height: TabItem.height)
                .padding(.trailing, showInspector == nil ? 8 : 0)
            if let showInspector {
                PlainIconButton(systemImage: "loupe", help: "Show Inspector (⌥⌘I)", action: showInspector)
                    .frame(height: TabItem.height)
                    .padding(.trailing, 8)
                    .disabled(model.activeTab?.graph != nil)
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

extension TabBar {
    /// Scrolls the strip just far enough to show the active tab (and "+",
    /// after the last one), once the strip has laid out a tab just added.
    private func reveal(with proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            guard let id = model.activeTabID else { return }
            let target = id == model.tabs.last?.id ? AnyHashable(Self.newTabID) : AnyHashable(id)
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(target) }
        }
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
        .modifier(IconHoverFill())
        .help("All Tabs")
    }
}
