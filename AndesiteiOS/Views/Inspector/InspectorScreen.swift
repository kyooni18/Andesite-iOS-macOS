import SwiftUI
import AndesiteCore

/// The open note's outline, properties, tags, links and local graph: the
/// Mac inspector's sections (and its model) in a touch-sized container.
/// On iPad it is the right-hand column; on iPhone, a sheet that steps
/// aside once something in it is chosen.
struct InspectorScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(GraphStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @AppStorage("inspector.pane") private var pane = InspectorPane.outline
    var safeArea = EdgeInsets()

    var body: some View {
        Group {
            if sizeClass == .compact {
                // iPhone: a sheet with its own bar.
                NavigationStack {
                    panes
                        .navigationTitle(pane.title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                }
            } else {
                // iPad: a column beside the note, aligned with the 44pt top strip.
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text(pane.title)
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        Button {
                            withAnimation(WorkspaceView.panel) { state.showsInspector = false }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityLabel("Close Inspector")
                    }
                    .frame(height: 36)
                    .padding(.horizontal, 12)
                    .frame(height: EditorChrome.barHeight, alignment: .bottom)
                    panes
                }
                .padding(.top, safeArea.top)
                .padding(.bottom, safeArea.bottom)
                .padding(.trailing, safeArea.trailing)
            }
        }
        // On iPhone, choosing a heading, link or tag returns to the note.
        .onChange(of: model.revealRequest) { _, request in if request != nil { stepAside() } }
        .onChange(of: model.openDocument?.id) { stepAside() }
        .onChange(of: model.tagFilter) { _, tag in if tag != nil { stepAside() } }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var panes: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $pane) {
                ForEach(InspectorPane.allCases) { option in
                    Label(option.title, systemImage: option.symbol).labelStyle(.iconOnly).tag(option)
                        .accessibilityLabel(option.title)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var content: some View {
        if let document = model.openDocument {
            if pane == .graph {
                let session = store.localSession(for: document.id)
                GraphView(session: session, open: { node, _ in state.openGraphNode(node) })
                    .modifier(GraphPreferences(session: session))
                    .id(document.id)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 4) {
                            Button { session.zoomToFit() } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                                .accessibilityLabel("Zoom to Fit")
                            Button {
                                stepAside()
                                state.showLocalGraph(document.id)
                            } label: { Image(systemName: "arrow.up.forward.app") }
                                .accessibilityLabel("Open Full Screen")
                        }
                        .buttonStyle(.bordered)
                        .padding(8)
                    }
                    .overlay { if store.data == nil { ProgressView() } }
                    .onChange(of: model.indexGeneration, initial: true) { store.refresh(from: model) }
                    .onChange(of: model.indexState) { store.refresh(from: model) }
            } else {
                ScrollView {
                    Group {
                        switch pane {
                        case .outline: OutlineSection(document: document)
                        case .properties: PropertiesSection(document: document)
                        case .tags: TagsSection(document: document)
                        case .backlinks: BacklinksSection()
                        case .outgoing: OutgoingLinksSection(document: document)
                        case .graph: EmptyView()
                        }
                    }
                    .padding(.bottom, 16)
                    // The Mac's compact rows, a little larger for fingers.
                    .environment(\.controlSize, .regular)
                }
            }
        } else {
            ContentUnavailableView("No Note", systemImage: "doc.text", description: Text("Open a note to see its outline, links and properties."))
        }
    }

    private func stepAside() {
        if sizeClass == .compact { dismiss() }
    }
}
