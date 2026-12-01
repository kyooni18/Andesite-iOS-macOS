import SwiftUI
import AndesiteCore

/// The open vault: the left sidebar and the main column (tab strip, then
/// the open tab or all tabs as cards), laid out like Yeet's. On a narrow
/// screen the sidebar is a drawer: the main column slides aside with
/// rounded corners while the sidebar slides in, and a swipe from the
/// leading edge drags it open. From 760 points wide it is a column.
struct WorkspaceView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var dragProgress: CGFloat?
    @State private var gestureWidth: CGFloat = 300
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.displayScale) private var displayScale

    /// A short settle into either endpoint, without a long rubbery tail.
    static let panel = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let persistentWidth: CGFloat = 760

    private var panelAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : Self.panel
    }

    var body: some View {
        @Bindable var state = state
        // The outer reader knows the screen's insets; the inner one, edge to
        // edge, lays out the columns.
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { geometry in
            let width = geometry.size.width
            let persistent = width >= Self.persistentWidth
            let usesTopTabBar = UIDevice.current.userInterfaceIdiom == .pad && sizeClass != .compact
            let sidebarWidth = persistent ? min(320, max(260, width * 0.25)) : min(320, max(268, width * 0.8))
            let progress = min(1, max(0, dragProgress ?? (state.showsSidebar ? 1 : 0)))
            let drawer = persistent ? 0 : progress
            let isInspectorAvailable = model.activeTab?.graph == nil
            let wantsInspector = sizeClass != .compact && state.showsInspector && isInspectorAvailable
            let inspectorWidth = min(320, max(260, width * 0.25))
            let sidebarTaken = (persistent && state.showsSidebar) ? sidebarWidth : 0
            let inspectorPersistent = wantsInspector && (width - sidebarTaken - inspectorWidth >= 420)
            let inspectorColumnWidth = inspectorPersistent ? inspectorWidth : 0
            let mainOffset = persistent ? sidebarWidth * progress : (sidebarWidth + 7) * progress
            let mainWidth = max(0, (persistent ? width - sidebarWidth * progress : width) - inspectorColumnWidth)
            let windowControls = Self.windowControlsWidth(geometry, topInset: insets.top)

            ZStack(alignment: .topLeading) {
                MainColumn(isSidebarPersistent: persistent, usesTopTabBar: usesTopTabBar, safeArea: insets,
                           leadingClearance: max(0, windowControls - mainOffset))
                    .frame(width: mainWidth, height: geometry.size.height)
                    .background(Color(uiColor: .systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 30 * drawer, style: .continuous))
                    .background {
                        RoundedRectangle(cornerRadius: 30 * drawer, style: .continuous)
                            .fill(Color(uiColor: .systemBackground))
                            // No shadow at rest (a column, or the drawer closed): a
                            // full-screen blurred shadow costs a pass every frame.
                            .shadow(color: .black.opacity(0.16 * Double(drawer)),
                                    radius: drawer > 0 ? 24 : 0, x: drawer > 0 ? -16 : 0)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 30 * drawer, style: .continuous)
                            // A shadow doesn't show on black: in dark mode the edge carries the depth.
                            .strokeBorder(Color.primary.opacity((colorScheme == .dark ? 0.18 : 0.055) * Double(progress)), lineWidth: 0.5)
                    }
                    .overlay(alignment: .leading) {
                        // Beside a column, the two surfaces need a hairline between them.
                        if persistent {
                            Rectangle().fill(Color(uiColor: .separator))
                                .frame(width: 1 / displayScale)
                                .opacity(Double(progress))
                                .accessibilityHidden(true)
                        }
                    }
                    .overlay {
                        // Over a shifted note, a tap closes the drawer.
                        if !persistent && state.showsSidebar {
                            Color.black.opacity(0.001)
                                .clipShape(RoundedRectangle(cornerRadius: 30 * drawer, style: .continuous))
                                .contentShape(Rectangle())
                                .onTapGesture { withAnimation(panelAnimation) { state.showsSidebar = false } }
                                .accessibilityLabel("Close Sidebar")
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .offset(x: mainOffset)
                    .zIndex(1)

                SidebarPanel(safeArea: insets, isPersistent: persistent, leadingClearance: windowControls)
                    .frame(width: sidebarWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                    // The keyboard (for search) covers the panel's foot
                    // instead of pushing it up; the note column still
                    // makes room for it.
                    .ignoresSafeArea(.keyboard)
                    // Always in the hierarchy; only moved and made touchable.
                    .offset(x: -(sidebarWidth + 7) * (1 - progress))
                    .allowsHitTesting(progress > 0.99 || (persistent && state.showsSidebar))
                    .accessibilityHidden(!state.showsSidebar)
                    .zIndex(0)

                if inspectorPersistent {
                    InspectorScreen(safeArea: insets)
                        .frame(width: inspectorWidth, height: geometry.size.height)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color(uiColor: .separator))
                                .frame(width: 1 / displayScale)
                                .accessibilityHidden(true)
                        }
                        .offset(x: width - inspectorWidth)
                        .zIndex(2)
                        .transition(.move(edge: .trailing))
                } else if wantsInspector {
                    let overlayWidth = min(320, max(280, width * 0.38))
                    Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(panelAnimation) { state.showsInspector = false } }
                        .accessibilityLabel("Close Inspector")
                        .accessibilityAddTraits(.isButton)
                        .zIndex(2)
                        .transition(.opacity)

                    InspectorScreen(safeArea: insets)
                        .frame(width: overlayWidth, height: geometry.size.height)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color(uiColor: .separator))
                                .frame(width: 1 / displayScale)
                                .accessibilityHidden(true)
                        }
                        .shadow(color: .black.opacity(0.14), radius: 20, x: -8)
                        .offset(x: width - overlayWidth)
                        .zIndex(3)
                        .transition(.move(edge: .trailing))
                }
            }
            .onAppear {
                gestureWidth = sidebarWidth + 7
                updateLayout(persistent: persistent)
            }
            .onChange(of: sidebarWidth) { _, value in gestureWidth = value + 7 }
            .onChange(of: persistent) { _, value in updateLayout(persistent: value) }
        }
            // Edge to edge, so the sliding note's rounded corners show; the
            // columns inside keep clear of the bars and the notch.
            .ignoresSafeArea(.container)
        }
        // Keep the outer surface at the window's full size. Only the inner
        // navigation container makes room for the keyboard exactly once.
        .ignoresSafeArea(.keyboard)
        .background(.background)
        .animation(panelAnimation, value: state.showsSidebar)
        .animation(panelAnimation, value: state.showsInspector)
        .background {
            if !state.isSidebarPersistent && !state.showsTabOverview {
                SidebarGestureBridge(
                    isEnabled: true,
                    isOpen: state.showsSidebar,
                    width: gestureWidth,
                    onProgress: { progress in
                        var transaction = Transaction()
                        transaction.animation = nil
                        withTransaction(transaction) { dragProgress = progress }
                    },
                    onEnd: { open in
                        withAnimation(panelAnimation) {
                            dragProgress = nil
                            state.showsSidebar = open
                        }
                    }
                )
                .frame(width: 0, height: 0)
            }
        }
        .sheet(isPresented: Binding(get: { state.showsInspector && sizeClass == .compact },
                                    set: { state.showsInspector = $0 })) {
            InspectorScreen()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fileActionDialogs()
    }

    /// How far the window controls (top left of a windowed iPad app) reach
    /// into the top row: nothing when they sit above it, in the status bar.
    private static func windowControlsWidth(_ geometry: GeometryProxy, topInset: CGFloat) -> CGFloat {
        guard #available(iOS 26.0, *) else { return 0 }
        let corner = geometry.containerCornerInsets.topLeading
        return corner.height > topInset + 0.5 ? corner.width : 0
    }

    /// A column on wide windows starts shown; a drawer starts closed.
    private func updateLayout(persistent: Bool) {
        guard persistent != state.isSidebarPersistent || dragProgress != nil else {
            state.isSidebarPersistent = persistent
            return
        }
        state.isSidebarPersistent = persistent
        dragProgress = nil
        state.showsSidebar = persistent
    }
}

/// The note side: the open tab, or every tab as a card, edge to edge under
/// two floating bars with no background of their own. A progressive blur
/// at the top and bottom keeps their buttons legible over the text, and
/// the note's title floats over the top one as it collapses. The inspector
/// is a column beside it on iPad, a sheet on iPhone.
struct MainColumn: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var chrome = EditorChrome()
    @State private var screenInsets = EdgeInsets()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isSidebarPersistent: Bool
    let usesTopTabBar: Bool
    let safeArea: EdgeInsets
    /// Room for the window controls at the leading end of the top bar.
    var leadingClearance: CGFloat = 0

    /// How far each blur reaches past its bar, fading out.
    private static let blurFade: CGFloat = 22
    private static let bottomBlurFade: CGFloat = 6

    var body: some View {
        @Bindable var state = state
        NavigationStack {
            Group {
                if usesTopTabBar {
                    VStack(spacing: 0) {
                        iPadTabBar(isSidebarPersistent: isSidebarPersistent, topInset: safeArea.top,
                                   leadingClearance: leadingClearance)
                        ZStack {
                            if state.showsTabOverview {
                                TabOverview()
                                    .overlay(alignment: .topTrailing) {
                                        Button("Done") { state.showsTabOverview = false }
                                            .font(.body.weight(.semibold))
                                            .buttonStyle(.bordered)
                                            .padding(16)
                                    }
                                    .transition(.opacity)
                            } else {
                                TabContent(usesTopTabBar: true)
                                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.25),
                                   value: state.showsTabOverview)
                    }
                    .ignoresSafeArea(.container, edges: .top)
                } else {
                    ZStack {
                        ZStack {
                            TabContent(usesTopTabBar: false)
                                // The blur snaps (animating it re-blurs the whole editor every
                                // frame); the overview fades in over it.
                                .blur(radius: state.showsTabOverview ? 5 : 0)
                                .transaction(value: state.showsTabOverview) { $0.animation = nil }
                                .scaleEffect(state.showsTabOverview ? 0.94 : 1)
                                .allowsHitTesting(!state.showsTabOverview)
                                .accessibilityHidden(state.showsTabOverview)
                            if state.showsTabOverview {
                                TabOverview()
                                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
                            }
                        }
                        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.25),
                                   value: state.showsTabOverview)
                        // Pages keep clear of the bars; the editor ignores this and
                        // scrolls underneath, insetting its text instead.
                        .safeAreaPadding(.top, EditorChrome.barHeight)
                        .safeAreaPadding(.bottom, chrome.isKeyboardVisible ? 0 : EditorChrome.barHeight)

                        ProgressiveBlur(edge: .top)
                            .frame(height: screenInsets.top + EditorChrome.barHeight + Self.blurFade)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        // Just the bar and the strip under it: the text stays sharp
                        // right down to the buttons.
                        ProgressiveBlur(edge: .bottom, maxRadius: 10)
                            .frame(height: screenInsets.bottom + EditorChrome.barHeight * 0.75 + Self.bottomBlurFade)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .ignoresSafeArea()
                            .opacity(chrome.isKeyboardVisible ? 0 : 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        if let document = model.openDocument, model.activeTab?.graph == nil, !state.showsTabOverview {
                            EditorTitleLayer(document: document, safeTop: screenInsets.top)
                                .id(document.id)
                                .ignoresSafeArea()
                                .transition(.opacity)
                        }

                        VStack(spacing: 0) {
                            EditorTopBar(isSidebarPersistent: isSidebarPersistent)
                            Spacer(minLength: 0)
                            EditorBottomBar(bottomInset: screenInsets.bottom)
                                .opacity(chrome.isKeyboardVisible ? 0 : 1)
                                .allowsHitTesting(!chrome.isKeyboardVisible)
                                .accessibilityHidden(chrome.isKeyboardVisible)
                        }
                        // The bottom bar fades where it is rather than riding up on the keyboard.
                        .ignoresSafeArea(.keyboard)
                    }
                    .background {
                        Color.clear
                            .ignoresSafeArea()
                            .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { screenInsets = $0 }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .environment(chrome)
    }
}

/// What the active tab shows: its note, its graph, or (an empty tab) a
/// start page.
struct TabContent: View {
    @Environment(VaultModel.self) private var model
    var usesTopTabBar = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Switching tabs scales the incoming page up from slightly smaller.
        ZStack {
            if let tab = model.activeTab, let graph = tab.graph {
                GraphScreen(tabID: tab.id, mode: graph.mode)
                    .id(tab.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.97), removal: .identity))
            } else {
                EditorScreen(usesTopTabBar: usesTopTabBar)
                    .id(model.activeTabID)
                    .transition(.asymmetric(insertion: .scale(scale: 0.97), removal: .identity))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.activeTabID)
    }
}
