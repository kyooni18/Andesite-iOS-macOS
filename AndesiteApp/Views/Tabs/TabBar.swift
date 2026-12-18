import SwiftUI

/// Persistent workspace chrome, level with the window controls: history,
/// tabs, new-tab and graph actions, and the tab list and inspector controls.
struct TabBar: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                                .modifier(TabReordering(tab: tab))
                                .id(tab.id)
                                .transition(tabTransition)
                        }
                    }
                    .padding(.leading, 4)
                    // Opened tabs grow in and closed ones shrink away while
                    // their neighbours slide over, instead of jumping.
                    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.tabs.map(\.id))
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                // With more tabs than fit, the active one is never left cut off.
                .onChange(of: model.activeTabID, initial: true) { reveal(with: proxy) }
                .onChange(of: model.tabs.count) { reveal(with: proxy) }
            }
            // Workspace actions stay reachable even when the tabs overflow.
            PlainIconButton(systemImage: "plus", help: "New Tab (⌘T)", action: model.newTab)
                .frame(height: TabItem.height)
                .padding(.leading, 2)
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
    private var tabTransition: AnyTransition {
        reduceMotion ? .identity : .scale(scale: 0.85, anchor: .bottom).combined(with: .opacity)
    }

    /// Reveals the active tab once a newly added tab has been laid out.
    /// The new-tab button is fixed outside this scroll region.
    private func reveal(with proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            guard let id = model.activeTabID else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(id) }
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
