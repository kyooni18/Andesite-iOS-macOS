import SwiftUI
import AndesiteCore

/// The bar over the note, like the Mac's tab strip: the tabs scroll
/// sideways, standing on the bar's bottom edge in the Mac's tab shape, with
/// "+" after them. The count button turns the tabs into cards (and back).
struct TabStrip: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let isSidebarPersistent: Bool

    static let height: CGFloat = 44
    static let tabHeight: CGFloat = 34

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if !state.showsSidebar || !isSidebarPersistent {
                BarButton(systemImage: "sidebar.leading", label: "Show Sidebar") {
                    withAnimation(WorkspaceView.panel) { state.showsSidebar = true }
                }
            } else {
                BarButton(systemImage: "sidebar.leading", label: "Hide Sidebar") {
                    withAnimation(WorkspaceView.panel) { state.showsSidebar = false }
                }
            }
            if sizeClass != .compact && !state.showsTabOverview {
                BarButton(systemImage: "chevron.backward", label: "Back") { model.goBack() }
                    .disabled(!model.canGoBack)
                BarButton(systemImage: "chevron.forward", label: "Forward") { model.goForward() }
                    .disabled(!model.canGoForward)
            }
            if state.showsTabOverview {
                Text(model.tabs.count == 1 ? "1 Tab" : "\(model.tabs.count) Tabs")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: Self.height)
            } else {
                tabs
            }
            TabCountButton()
            if !state.showsTabOverview {
                // The inspector beside the note's menu, top right.
                BarButton(systemImage: "loupe", label: state.showsInspector ? "Hide Inspector" : "Show Inspector") {
                    state.showsInspector.toggle()
                }
                .disabled(sizeClass == .compact && model.openDocument == nil)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: Self.height, alignment: .bottom)
        .background(alignment: .bottom) { Divider() }
        .background(Color.primary.opacity(0.045).ignoresSafeArea(edges: .top))
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(model.tabs) { tab in
                        TabChip(tab: tab, isActive: tab.id == model.activeTabID,
                                width: sizeClass == .compact ? 170 : 220)
                            .id(tab.id)
                    }
                    BarButton(systemImage: "plus", label: "New Tab") { state.newTab() }
                        .frame(height: Self.tabHeight)
                }
                .padding(.horizontal, 6)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: model.activeTabID, initial: true) { _, id in
                guard let id else { return }
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// One tab: its title and a close button, in the Mac's `TabShape`. The
/// active tab takes the note's background and opens into it.
private struct TabChip: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let tab: EditorTab
    let isActive: Bool
    let width: CGFloat

    var body: some View {
        HStack(spacing: 2) {
            if tab.graph != nil {
                Image(systemName: "point.3.connected.trianglepath.dotted").font(.caption).foregroundStyle(.secondary)
            }
            Text(tab.title)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
            if isActive {
                Button { model.requestCloseTab(tab.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Tab")
            }
        }
        .padding(.leading, TabShape.flare + 10)
        .padding(.trailing, TabShape.flare + (isActive ? 2 : 12))
        // As wide as the title needs, within limits.
        .frame(minWidth: 80, maxWidth: width, minHeight: TabStrip.tabHeight, maxHeight: TabStrip.tabHeight, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            if isActive {
                TabShape().fill(Color(uiColor: .systemBackground))
                    .overlay(TabShape(closed: false).stroke(Color(uiColor: .separator), lineWidth: 0.5))
            } else {
                // A hairline between inactive tabs, so each reads as one.
                Rectangle().fill(Color(uiColor: .separator))
                    .frame(width: 0.5, height: 16)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, TabShape.flare)
            }
        }
        // Neighbouring tabs overlap by their flares, as on the Mac.
        .padding(.horizontal, -TabShape.flare / 2)
        .contentShape(TabShape())
        .zIndex(isActive ? 1 : 0)
        .onTapGesture {
            model.activateTab(tab.id)
            state.showEditor()
        }
        .contextMenu {
            if model.canBookmark(tab) {
                let isBookmarked = model.isBookmarked(tab)
                Button { model.toggleBookmark(for: tab) } label: {
                    Label(isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
                }
            }
            Button { model.requestCloseTab(tab.id) } label: { Label("Close Tab", systemImage: "xmark") }
            Button {
                for other in model.tabs where other.id != tab.id { model.requestCloseTab(other.id) }
            } label: { Label("Close Other Tabs", systemImage: "xmark.square") }
        }
        .hoverEffect(.highlight)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

/// The number of tabs in a rounded square (as in Safari and Obsidian):
/// switches between the open tab and all tabs as cards.
struct TabCountButton: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        Button {
            state.showsTabOverview.toggle()
            if state.showsTabOverview { state.showsSidebar = state.isSidebarPersistent && state.showsSidebar }
        } label: {
            Group {
                if state.showsTabOverview {
                    Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 8)
                } else {
                    Text("\(model.tabs.count)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, model.tabs.count > 9 ? 3 : 0)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary, lineWidth: 1.6))
                }
            }
            .frame(minWidth: 44, minHeight: TabStrip.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(state.showsTabOverview ? "Done" : "Show All Tabs, \(model.tabs.count)")
    }
}

/// The open note's actions.
struct NoteMenu: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            if let document = model.openDocument {
                Section(document.title) {
                    let isBookmarked = model.bookmarks.bookmark(forFile: document.path) != nil
                    Button { model.bookmarks.toggleFile(document.path) } label: {
                        Label(isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
                    }
                    Button { model.renamingPath = document.path } label: { Label("Rename", systemImage: "pencil") }
                    Button { state.movingPath = document.path } label: { Label("Move…", systemImage: "folder") }
                    if let url = model.fileURL(document.path) {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    Button { state.showLocalGraph(document.id) } label: {
                        Label("Local Graph", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    Button(role: .destructive) { model.deletionRequest = document.path } label: { Label("Delete", systemImage: "trash") }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 18))
                .frame(width: 44, height: TabStrip.height)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Note Actions")
    }
}

/// A plain icon button sized for a finger, for the bars.
struct BarButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .frame(width: 44, height: TabStrip.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
    }
}
