import SwiftUI
import AndesiteCore

/// Desktop-class top tab strip for iPad: sidebar toggle, navigation history,
/// scrollable macOS-style shaped tabs, new tab / tab list, note actions, find,
/// and inspector toggle. No bottom toolbar is used alongside this strip.
struct iPadTabBar: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(EditorChrome.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var tabSelection
    let isSidebarPersistent: Bool
    let topInset: CGFloat
    /// Room for the window controls at the top left of a windowed iPad app,
    /// as `TitleRow.controlsWidth` does on the Mac.
    var leadingClearance: CGFloat = 0

    var body: some View {
        let hasNote = model.openDocument != nil && model.activeTab?.graph == nil
        let hidesSidebar = state.showsSidebar && isSidebarPersistent

        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: 2) {
                StripIconButton(
                    systemImage: "sidebar.leading",
                    label: hidesSidebar ? "Hide Sidebar" : "Show Sidebar",
                    width: 38
                ) {
                    withAnimation(WorkspaceView.panel) { state.showsSidebar = !hidesSidebar }
                }
                StripIconButton(systemImage: "chevron.left", label: "Back") {
                    model.goBack()
                }
                .disabled(!model.canGoBack)
                StripIconButton(systemImage: "chevron.right", label: "Forward") {
                    model.goForward()
                }
                .disabled(!model.canGoForward)
            }
            .frame(height: iPadTabItem.height)
            .padding(.leading, 8 + leadingClearance)
            .padding(.trailing, 4)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                            iPadTabItem(tab: tab, number: index + 1, isActive: tab.id == model.activeTabID,
                                        selection: tabSelection)
                                .modifier(TabReordering(tab: tab))
                                .id(tab.id)
                                // New tabs grow in from the strip; closed ones shrink away
                                // while their neighbours close the gap.
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.85, anchor: .bottom)),
                                    removal: .opacity.combined(with: .scale(scale: 0.85, anchor: .bottom))))
                        }
                    }
                    // The selected tab's shape slides to the newly active tab.
                    .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: model.tabs.map(\.id))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: model.activeTabID)
                    .padding(.leading, 4)
                    .padding(.trailing, 4)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onChange(of: model.activeTabID, initial: true) { reveal(with: proxy) }
                .onChange(of: model.tabs.count) { reveal(with: proxy) }
            }

            HStack(spacing: 2) {
                StripIconButton(systemImage: "plus", label: "New Tab") {
                    state.newTab()
                }
                .disabled(model.vaultURL == nil)

                TabListMenu()

                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 1 / displayScale, height: 18)
                    .padding(.horizontal, 4)
                    .accessibilityHidden(true)

                StripIconButton(systemImage: "square.and.pencil", label: "New Note") {
                    Task {
                        await model.createUntitledDocument(in: model.currentFolder)
                        state.showEditor()
                    }
                }
                .disabled(model.vaultURL == nil)

                StripIconButton(
                    systemImage: "magnifyingglass",
                    label: "Find in Note",
                    isActive: chrome.showsFind
                ) {
                    chrome.showsFind.toggle()
                }
                .keyboardShortcut("f")
                .disabled(!hasNote)

                if hasNote {
                    NoteMenu()
                        .frame(width: 36, height: iPadTabItem.height)
                }

                StripIconButton(
                    systemImage: "loupe",
                    label: state.showsInspector ? "Hide Inspector" : "Show Inspector",
                    isActive: state.showsInspector && model.activeTab?.graph == nil
                ) {
                    withAnimation(WorkspaceView.panel) { state.showsInspector.toggle() }
                }
                .disabled(model.activeTab?.graph != nil)
            }
            .frame(height: iPadTabItem.height)
            .padding(.leading, 2)
            .padding(.trailing, 8)
        }
        .frame(height: EditorChrome.barHeight, alignment: .bottom)
        .padding(.top, topInset)
        .background(alignment: .bottom) {
            Divider()
        }
        .background {
            ZStack {
                Color(uiColor: .systemBackground)
                Color.primary.opacity(0.045)
            }
        }
    }

    private func reveal(with proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            guard let id = model.activeTabID else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(id) }
        }
    }
}

/// One tab in the iPad top strip, styled like macOS Andesite's `TabItem`.
private struct iPadTabItem: View {
    static let height: CGFloat = 36

    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let tab: EditorTab
    let number: Int
    let isActive: Bool
    let selection: Namespace.ID
    @State private var isHovering = false

    private var showsCloseButton: Bool { isActive || isHovering }

    var body: some View {
        ZStack(alignment: .trailing) {
            selectionButton
            if showsCloseButton {
                closeButton
                    .padding(.trailing, TabShape.flare + 3)
            }
        }
        .background {
            if isActive {
                TabShape(radius: 8).fill(Color(uiColor: .systemBackground))
                    .overlay(TabShape(radius: 8, closed: false).stroke(Color(uiColor: .separator), lineWidth: 1 / displayScale))
                    .matchedGeometryEffect(id: "selected", in: selection)
            } else if isHovering {
                TabShape(radius: 8).fill(Color.primary.opacity(0.05))
            } else {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 1 / displayScale, height: 14)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, TabShape.flare)
            }
        }
        .padding(.horizontal, -TabShape.flare / 2)
        .contentShape(TabShape(radius: 8))
        .zIndex(isActive ? 1 : 0)
        .onHover { isHovering = $0 }
        .contextMenu {
            if model.canBookmark(tab) {
                Button(model.isBookmarked(tab) ? "Remove Bookmark" : "Bookmark") {
                    model.toggleBookmark(for: tab)
                }
                Divider()
            }
            Button("Close Tab") { model.requestCloseTab(tab.id) }
            Button("Close Other Tabs") {
                for other in model.tabs where other.id != tab.id {
                    model.requestCloseTab(other.id)
                }
            }
            .disabled(model.tabs.count < 2)
        }
    }

    private var selectionButton: some View {
        Button {
            model.activateTab(tab.id)
            state.showsTabOverview = false
        } label: {
            HStack(spacing: 4) {
                Group {
                    if tab.graph != nil {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                    } else {
                        Text(tab.title)
                    }
                }
                .font(.system(size: 13, weight: isActive ? .medium : .regular))
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsCloseButton {
                    Color.clear.frame(width: 20, height: 20)
                }
            }
            .padding(.leading, TabShape.flare + 10)
            .padding(.trailing, TabShape.flare + 4)
            .frame(width: tab.graph == nil ? 168 : (showsCloseButton ? 74 : 52), height: Self.height)
            .contentShape(TabShape(radius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(tab.title))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var closeButton: some View {
        Button {
            model.requestCloseTab(tab.id)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(Text("Close Tab"))
    }
}

/// Lists all open tabs and allows jumping to any of them or opening the card grid.
private struct TabListMenu: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        Menu {
            ForEach(model.tabs) { tab in
                Button {
                    model.activateTab(tab.id)
                    state.showsTabOverview = false
                } label: {
                    if tab.id == model.activeTabID {
                        Label(tab.title, systemImage: "checkmark")
                    } else {
                        Text(tab.title)
                    }
                }
            }
            Divider()
            Button {
                state.showsTabOverview.toggle()
            } label: {
                Label(state.showsTabOverview ? "Hide All Tabs" : "Show All Tabs", systemImage: "square.grid.2x2")
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: iPadTabItem.height)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("All Tabs")
    }
}

/// Compact icon button tailored to the iPad top tab strip.
private struct StripIconButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    var width: CGFloat = 34
    var isActive: Bool = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: width, height: iPadTabItem.height)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                    }
                }
                .opacity(isEnabled ? 1 : 0.35)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// The active note's vault path and word/character count below the iPad tab bar.
struct iPadPathBar: View {
    let document: OpenDocument
    /// Nil until the first count of this note is in.
    @State private var counts: (words: Int, characters: Int)?

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(Array(components.enumerated()), id: \.offset) { index, component in
                    if index > 0 {
                        Text("/").foregroundStyle(.tertiary)
                    }
                    Text(component)
                        .foregroundStyle(index == components.count - 1 ? .primary : .secondary)
                        .lineLimit(1)
                }
            }
            .font(.system(size: 12.5))
            Spacer(minLength: 12)
            Text("\(counts?.words ?? 0) words · \(counts?.characters ?? 0) characters")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .contentTransition(.numericText())
                .opacity(counts == nil ? 0 : 1)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .bottom) { Divider() }
        // Counted off the main thread once typing pauses (at once for a newly
        // opened note): a long note takes a while to walk character by
        // character, and the keystroke shouldn't wait for it.
        .task(id: document.text) {
            let text = document.text
            if counts != nil {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            let result = await Task.detached(priority: .utility) { NoteStats.counts(text) }.value
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.2)) { counts = result }
        }
        .onChange(of: document.id) { counts = nil }
    }

    private var components: [String] {
        let folders = document.path.split(separator: "/").dropLast().map(String.init)
        return folders + [document.title]
    }
}
