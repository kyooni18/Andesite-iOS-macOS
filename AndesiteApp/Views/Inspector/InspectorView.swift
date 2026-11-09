import SwiftUI

/// What the inspector shows, one at a time.
enum InspectorPane: String, CaseIterable, Identifiable {
    case outline, properties, tags, backlinks, outgoing, graph

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outline: String(localized: "Outline")
        case .properties: String(localized: "Properties")
        case .tags: String(localized: "Tags")
        case .backlinks: String(localized: "Backlinks")
        case .outgoing: String(localized: "Outgoing Links")
        case .graph: String(localized: "Local Graph")
        }
    }

    var symbol: String {
        switch self {
        case .outline: "list.bullet.indent"
        case .properties: "slider.horizontal.3"
        case .tags: "tag"
        case .backlinks: "arrow.uturn.backward"
        case .outgoing: "arrow.up.right"
        case .graph: "point.3.connected.trianglepath.dotted"
        }
    }
}

#if os(macOS)
/// The right-hand sidebar: one view of the active note at a time (its
/// outline, properties, tags, backlinks, outgoing links or local graph),
/// chosen with the switcher along the bottom.
struct InspectorView: View {
    static let widthRange: ClosedRange<Double> = 200...480

    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    @AppStorage("inspector.pane") private var pane = InspectorPane.outline
    let toggleInspector: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                if let document = model.openDocument {
                    if pane == .graph {
                        LocalGraphPane(document: document)
                            .id(document.id)
                    } else {
                        ScrollView {
                            content(document)
                                .padding(.bottom, 12)
                        }
                    }
                } else {
                    // Nothing to inspect: the pane stays quiet.
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            switcher
        }
        .background(InspectorUpdater())
    }

    @ViewBuilder private func content(_ document: OpenDocument) -> some View {
        switch pane {
        case .outline: OutlineSection(document: document)
        case .properties: PropertiesSection(document: document)
        case .tags: TagsSection(document: document)
        case .backlinks: BacklinksSection()
        case .outgoing: OutgoingLinksSection(document: document)
        case .graph: EmptyView()
        }
    }

    /// One button per pane along the bottom edge.
    private var switcher: some View {
        HStack(spacing: 2) {
            ForEach(InspectorPane.allCases) { option in
                InspectorTabButton(pane: option, isSelected: option == pane) { pane = option }
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
    }

    /// Level with the tab strip: the inspector's own controls.
    private var header: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            PlainIconButton(systemImage: "sidebar.right", help: "Hide Inspector (⌥⌘I)", action: toggleInspector)
                .padding(.trailing, 8)
        }
        .padding(.top, 2 * TitleRow.centerY - TitleRow.height)
        .frame(height: TitleRow.height)
        .background(Color.primary.opacity(0.045))
    }
}
#endif

/// Keeps the inspector in step with the active document, its text and the
/// index. A view of its own, so a keystroke re-evaluates only this.
struct InspectorUpdater: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector

    var body: some View {
        Color.clear
            .onChange(of: model.openDocument?.id, initial: true) { inspector.follow(model) }
            .onChange(of: model.openDocument?.text) { inspector.follow(model) }
            .onChange(of: model.openDocument?.path) { inspector.follow(model) }
            .onChange(of: model.indexGeneration) { inspector.follow(model) }
    }
}

/// A pane's title (with a count and an optional action), then its content.
struct InspectorSection<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    var count: Int?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let accessory: () -> Accessory

    init(_ title: LocalizedStringKey, id: String, count: Int? = nil,
         @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.count = count
        self.content = content
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                accessory()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
            content()
                .padding(.horizontal, 8)
        }
    }
}

/// One of the switcher's buttons: the pane's symbol, its name on hover and
/// for accessibility, the selected one in the accent colour.
private struct InspectorTabButton: View {
    let pane: InspectorPane
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: select) {
            Image(systemName: pane.symbol)
                .font(.system(size: 13))
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 5).fill(
                    isSelected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(pane.title)
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A short line of tertiary text, for a section with nothing to show.
struct InspectorPlaceholder: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
    }
}

/// A row that highlights under the pointer and runs `action` when clicked.
struct InspectorRow<Label: View>: View {
    var isSelected = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(
                    isSelected ? AnyShapeStyle(.tint.opacity(0.18))
                        : AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
