import SwiftUI
import AndesiteCore

/// A graph tab: the vault's graph or a note's neighbourhood, with the
/// Mac's session, layout and drawing, driven by touch. A search field and
/// the view controls float over it; filters and forces are in a sheet.
struct GraphScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(GraphStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    let tabID: UUID
    let mode: GraphTab.Mode
    @State private var showsOptions = false

    var body: some View {
        let session = store.session(for: tabID, mode: mode)
        GraphView(session: session, open: { node, _ in state.openGraphNode(node) })
            .modifier(GraphPreferences(session: session))
            .background(Color(uiColor: .systemBackground))
            .overlay { placeholder(session) }
            .overlay(alignment: .top) { controls(session) }
            .overlay(alignment: .bottomLeading) { legend(session) }
            .sheet(isPresented: Binding(get: { showsOptions && sizeClass == .compact },
                                        set: { showsOptions = $0 })) {
                GraphOptionsSheet(session: session)
                    .presentationDetents([.medium, .large])
            }
            .onChange(of: model.indexGeneration, initial: true) { store.refresh(from: model) }
            .onChange(of: model.indexState) { store.refresh(from: model) }
            .onChange(of: model.tabs.map(\.id)) { _, tabs in store.keepSessions(for: tabs) }
    }
    private func controls(_ session: GraphSession) -> some View {
        @Bindable var session = session
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search notes or #tags", text: $session.searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { session.revealFirstMatch() }
                if !session.searchText.isEmpty {
                    Text("\(session.matches.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button { session.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Clear Search")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, session.searchText.isEmpty ? 12 : 4)
            .frame(height: 44)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: Capsule())
            Spacer(minLength: 0)
            Button { session.zoomToFit() } label: {
                Image(systemName: "arrow.up.left.and.down.right.magnifyingglass").frame(width: 44, height: 44)
            }
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel("Zoom to Fit")
            .keyboardShortcut("0")
            Menu {
                Button { session.resetView() } label: { Label("Reset View", systemImage: "scope") }
                Button { session.relayout() } label: { Label("Lay Out Again", systemImage: "arrow.triangle.2.circlepath") }
                Divider()
                Button { showsOptions = true } label: { Label("Filters and Forces…", systemImage: "slider.horizontal.3") }
            } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
            }
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel("Graph Options")
            .popover(isPresented: Binding(get: { showsOptions && sizeClass != .compact },
                                          set: { showsOptions = $0 })) {
                GraphOptionsSheet(session: session)
                    .frame(width: 340, height: 480)
            }
        }
        .padding(12)
    }

    @ViewBuilder private func placeholder(_ session: GraphSession) -> some View {
        if let failure = store.failure {
            ContentUnavailableView("No Graph", systemImage: "exclamationmark.triangle", description: Text(failure))
        } else if store.data == nil {
            VStack(spacing: 8) {
                ProgressView()
                Text(model.indexState == .ready ? "Building the graph…" : "Waiting for the vault to be indexed…")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else if session.isCenterMissing {
            ContentUnavailableView("Not in the Graph", systemImage: "questionmark.circle",
                                   description: Text("This note may have been deleted, or not indexed yet."))
        } else if session.nodeCount == 0 {
            ContentUnavailableView("No Notes", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text("No notes match the filters."))
        }
    }

    @ViewBuilder private func legend(_ session: GraphSession) -> some View {
        if session.subset.center != nil, store.data != nil {
            HStack(spacing: 10) {
                LegendItem(color: .accentColor, text: "links to")
                LegendItem(color: .orange, text: "linked from")
                LegendItem(color: .purple, text: "both")
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .padding()
        }
    }
}

private struct LegendItem: View {
    let color: Color
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

/// Filters, display and forces, stored like the Mac's (and shared by
/// every graph); the tag and folder filters belong to this graph.
struct GraphOptionsSheet: View {
    @Environment(GraphStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: GraphSession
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
        NavigationStack {
            Form {
                Section("Filters") {
                    Picker("Tag", selection: $session.filter.tag) {
                        Text("All").tag(String?.none)
                        ForEach((store.data?.tags ?? []).prefix(500), id: \.self) { Text("#" + $0).tag(Optional($0)) }
                    }
                    Picker("Folder", selection: $session.filter.folder) {
                        Text("All").tag(String?.none)
                        ForEach((store.data?.folders ?? []).prefix(500), id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    Toggle("Notes Without Links", isOn: $showIsolated)
                    Toggle("Tags", isOn: $showTags)
                    Toggle("Unresolved Links", isOn: $showUnresolved)
                    Toggle("Attachments", isOn: $showAttachments)
                    if session.mode != .global {
                        Stepper("Depth: \(localDepth)", value: $localDepth, in: 1...3)
                    }
                }
                Section("Display") {
                    LabeledSlider(title: "Node Size", value: $nodeSize, range: 0.4...3)
                }
                Section("Forces") {
                    LabeledSlider(title: "Link Distance", value: $linkDistance, range: 20...250)
                    LabeledSlider(title: "Repulsion", value: $repulsion, range: 20...1200)
                    LabeledSlider(title: "Centre Force", value: $centerForce, range: 0...0.3)
                }
                Section {
                    Button("Restore Defaults") {
                        nodeSize = 1; linkDistance = 70; repulsion = 260; centerForce = 0.05
                        showIsolated = true; showAttachments = false; showTags = false; showUnresolved = true
                        localDepth = 1
                    }
                }
            }
            .navigationTitle("Graph Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Slider(value: $value, in: range) { Text(title) }
        }
    }
}
