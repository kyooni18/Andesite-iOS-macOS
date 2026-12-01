import SwiftUI

/// The main window: the sidebar, the tabbed editor and the inspector, each
/// pane with a handle to resize it, all drawn up into a transparent title
/// bar. (A custom layout rather than NavigationSplitView, whose editor
/// column gets an opaque title-bar background that would cover the tab strip.)
struct ContentView: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: SidebarSheet?
    @State private var inspector = InspectorModel()
    @State private var graphs = GraphStore()
    @AppStorage("sidebarVisible") private var isSidebarVisible = true
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = 240
    @AppStorage("inspectorVisible") private var isInspectorVisible = true
    @AppStorage("inspectorWidth") private var inspectorWidth: Double = 260

    private var isInspectorAvailable: Bool { model.activeTab?.graph == nil }
    // Graphs use the full work area without changing the user's preference
    // for the inspector when they return to a document or empty tab.
    private var showsInspector: Bool { isInspectorVisible && isInspectorAvailable }

    var body: some View {
        HStack(spacing: 0) {
            if isSidebarVisible {
                // The pane and its handle slide as one, so the line never
                // pops in ahead of the pane.
                HStack(spacing: 0) {
                    DocumentSidebar(present: { sheet = $0 }, toggleSidebar: toggleSidebar)
                        .frame(width: sidebarWidth)
                        .background(Color(nsColor: .windowBackgroundColor))
                    SidebarResizeHandle(width: $sidebarWidth)
                }
                .transition(paneTransition(edge: .leading))
            }
            DetailView(createDocument: createDocument,
                       toggleSidebar: isSidebarVisible ? nil : { toggleSidebar() },
                       toggleInspector: showsInspector ? nil : { toggleInspector() })
                .background(Color(nsColor: .textBackgroundColor))
                .frame(minWidth: 360)
            if showsInspector {
                HStack(spacing: 0) {
                    SidebarResizeHandle(width: $inspectorWidth, range: InspectorView.widthRange, resizesTrailingPane: true)
                    InspectorView(toggleInspector: toggleInspector)
                        .frame(width: inspectorWidth)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
                .transition(paneTransition(edge: .trailing))
            }
        }
        .environment(inspector)
        .environment(graphs)
        .ignoresSafeArea(edges: .top)
        .frame(minWidth: 700, minHeight: 420)
        // A transparent, full-height title bar; the sidebar header and the tab
        // strip draw that row.
        .background(WindowChrome(rowHeight: TitleRow.height, centerY: TitleRow.centerY,
                                 leadingInset: TitleRow.controlsLeading))
        .navigationTitle(model.openDocument?.title ?? model.vaultName ?? "Andesite")
        .focusedSceneValue(\.newDocumentAction, newDocumentAction)
        .focusedSceneValue(\.toggleInspectorAction, inspectorAction)
        // The previous vault's graph is of no use in the next one.
        .onChange(of: model.vaultURL) { graphs.reset() }
        .sheet(item: $sheet, content: sheetContent)
        .unsavedChangesAlert()
        .errorAlert()
    }

    @ViewBuilder private func sheetContent(_ sheet: SidebarSheet) -> some View {
        switch sheet {
        case .move(let path): MoveSheet(path: path)
        }
    }

    private var newDocumentAction: (() -> Void)? {
        model.vaultURL == nil ? nil : { createDocument() }
    }

    private var inspectorAction: (() -> Void)? {
        isInspectorAvailable ? { toggleInspector() } : nil
    }

    private func createDocument() {
        model.beginNewItem(.document)
    }

    /// A critically damped spring: quick to start, settling without a bounce.
    /// With Reduce Motion the panes fade in place instead of sliding.
    private var paneAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.3)
    }

    private func paneTransition(edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    private func toggleSidebar() {
        withAnimation(paneAnimation) { isSidebarVisible.toggle() }
    }

    private func toggleInspector() {
        guard isInspectorAvailable else { return }
        withAnimation(paneAnimation) { isInspectorVisible.toggle() }
    }
}
