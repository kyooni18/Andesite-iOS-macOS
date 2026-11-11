import SwiftUI

/// A graph tab: the vault graph or a note's local graph, with a panel of
/// search, filters and forces in the corner. Display and force settings
/// are remembered for every graph; filters belong to the tab.
struct GraphTabView: View {
    @Environment(VaultModel.self) private var model
    @Environment(GraphStore.self) private var store
    let tabID: UUID
    let graph: GraphTab

    var body: some View {
        let session = store.session(for: tabID, mode: graph.mode)
        GraphView(session: session, open: { model.openGraphNode($0, inNewTab: $1) })
            .modifier(GraphPreferences(session: session))
            .overlay(alignment: .topTrailing) { GraphControls(session: session) }
            .overlay(alignment: .bottomLeading) { status(session) }
            .overlay { placeholder(session) }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: model.indexGeneration, initial: true) { store.refresh(from: model) }
            .onChange(of: model.indexState) { store.refresh(from: model) }
            .onChange(of: model.tabs.map(\.id)) { _, tabs in store.keepSessions(for: tabs) }
    }


    @ViewBuilder private func placeholder(_ session: GraphSession) -> some View {
        if let failure = store.failure {
            GraphMessage(text: "\(failure)")
        } else if store.data == nil {
            if model.vaultURL == nil {
                GraphMessage(text: "Open a vault to see its graph.")
            } else {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(model.indexState == .ready ? "Building the graph…" : "Waiting for the vault to be indexed…")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        } else if session.isCenterMissing {
            GraphMessage(text: "“\(graph.centerTitle ?? "This note")” isn’t in the graph. It may have been deleted, or not indexed yet.")
        } else if session.nodeCount == 0 {
            GraphMessage(text: "No notes match the filters.")
        }
    }

    private func status(_ session: GraphSession) -> some View {
        HStack(spacing: 6) {
            if store.isLoading && store.data != nil {
                ProgressView().controlSize(.mini)
                Text("Updating").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            if session.subset.center != nil {
                Legend(color: .accentColor, text: "links to")
                Legend(color: .orange, text: "linked from")
                Legend(color: .purple, text: "both")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(10)
        .opacity(store.data == nil || !(session.subset.center != nil || store.isLoading) ? 0 : 1)
    }
}

/// The corner panel: search, filters, display and forces, and view buttons.
struct GraphControls: View {
    @Environment(GraphStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var session: GraphSession
    @AppStorage("graph.panelOpen") private var isOpen = true
    @AppStorage("graph.nodeSize") private var nodeSize = 1.0
    @AppStorage("graph.linkDistance") private var linkDistance = 70.0
    @AppStorage("graph.repulsion") private var repulsion = 260.0
    @AppStorage("graph.centerForce") private var centerForce = 0.05
    @AppStorage("graph.showIsolated") private var showIsolated = true
    @AppStorage("graph.showAttachments") private var showAttachments = false
    @AppStorage("graph.showTags") private var showTags = false
    @AppStorage("graph.showUnresolved") private var showUnresolved = true
    @AppStorage("graph.localDepth") private var localDepth = 1

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 2) {
                PlainIconButton(systemImage: "arrow.up.left.and.down.right.magnifyingglass", help: "Zoom to Fit") { session.zoomToFit() }
                PlainIconButton(systemImage: "scope", help: "Reset View") { session.resetView() }
                PlainIconButton(systemImage: "arrow.triangle.2.circlepath", help: "Lay Out Again") { session.relayout() }
                PlainIconButton(systemImage: isOpen ? "slider.horizontal.below.square.filled.and.square" : "slider.horizontal.3",
                                help: isOpen ? "Hide Settings" : "Show Settings") {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { isOpen.toggle() }
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            .layoutPriority(1)
            if isOpen {
                // Keep the toolbar reachable. Use the natural panel height
                // when it fits, and one scroll owner on shorter windows.
                ViewThatFits(in: .vertical) {
                    panel.fixedSize(horizontal: false, vertical: true)
                    ScrollView(.vertical) { panel }
                        .scrollBounceBehavior(.basedOnSize)
                }
                .frame(width: 220)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find a note or #tag", text: $session.searchText)
                    .textFieldStyle(.plain)
                    .onSubmit { session.revealFirstMatch() }
                if !session.searchText.isEmpty {
                    Text("\(session.matches.count)").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))

            group("Filters") {
                filterMenu(title: "Tag", value: session.filter.tag.map { "#" + $0 }, options: store.data?.tags ?? [],
                           label: { "#" + $0 }) { session.filter.tag = $0 }
                filterMenu(title: "Folder", value: session.filter.folder, options: store.data?.folders ?? [],
                           label: { $0 }) { session.filter.folder = $0 }
                Toggle("Notes without links", isOn: $showIsolated)
                Toggle("Tags", isOn: $showTags)
                    .help("Show each tag as a node linked to its notes")
                Toggle("Unresolved links", isOn: $showUnresolved)
                    .help("Show links to notes that don’t exist yet")
                Toggle("Attachments", isOn: $showAttachments)
                if session.mode != .global {
                    Stepper("Depth: \(localDepth)", value: $localDepth, in: 1...3)
                }
            }
            group("Display") {
                slider("Node size", value: $nodeSize, in: 0.4...3)
            }
            group("Forces") {
                slider("Link distance", value: $linkDistance, in: 20...250)
                slider("Repulsion", value: $repulsion, in: 20...1200)
                slider("Centre force", value: $centerForce, in: 0...0.3)
            }
        }
        .toggleStyle(.checkbox)
        .controlSize(.small)
        .font(.system(size: 11.5))
        .padding(10)
    }

    private func group<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(.secondary)
            Slider(value: value, in: range).labelsHidden()
        }
    }

    private func filterMenu(title: LocalizedStringKey, value: String?, options: [String], label: @escaping (String) -> String,
                            choose: @escaping (String?) -> Void) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Menu(value ?? String(localized: "All")) {
                Button("All") { choose(nil) }
                if !options.isEmpty { Divider() }
                ForEach(options.prefix(500), id: \.self) { option in
                    Button(label(option)) { choose(option) }
                }
            }
            .menuStyle(.button)
            .fixedSize()
        }
    }

}

private struct Legend: View {
    let color: Color
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }
}

private struct GraphMessage: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding()
        .allowsHitTesting(false)
    }
}

/// The active note's neighbourhood in the inspector: the same graph view as
/// a graph tab, without the settings panel (which a graph tab's changes).
struct LocalGraphPane: View {
    @Environment(VaultModel.self) private var model
    @Environment(GraphStore.self) private var store
    let document: OpenDocument

    var body: some View {
        let session = store.localSession(for: document.id)
        GraphView(session: session, open: { model.openGraphNode($0, inNewTab: $1) })
            .modifier(GraphPreferences(session: session))
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 0) {
                    PlainIconButton(systemImage: "arrow.up.left.and.down.right.magnifyingglass", help: "Zoom to Fit") { session.zoomToFit() }
                    PlainIconButton(systemImage: "macwindow", help: "Open in a Tab (⇧⌥⌘G)") { model.openGraph(local: true) }
                }
                .padding(6)
            }
            .overlay {
                if store.data == nil {
                    ProgressView().controlSize(.small)
                } else if session.isCenterMissing {
                    Text("This note isn’t indexed yet.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .onChange(of: model.indexGeneration, initial: true) { store.refresh(from: model) }
            .onChange(of: model.indexState) { store.refresh(from: model) }
    }
}
