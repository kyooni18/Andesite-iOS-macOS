import SwiftUI

/// The right-hand pane: what the active document contains (outline,
/// properties, tags) and how it connects (backlinks, outgoing links), in
/// sections that fold independently.
struct InspectorView: View {
    static let widthRange: ClosedRange<Double> = 200...480

    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    let toggleInspector: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let document = model.openDocument {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        OutlineSection(document: document)
                        PropertiesSection(document: document)
                        TagsSection(document: document)
                        BacklinksSection()
                        OutgoingLinksSection(document: document)
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.automatic)
            } else {
                // Nothing to inspect: the pane stays quiet.
                Spacer(minLength: 0)
            }
        }
        .background(InspectorUpdater())
    }

    /// Level with the tab strip: the inspector's own controls.
    private var header: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            PlainIconButton(systemImage: "point.3.connected.trianglepath.dotted", help: "Open Local Graph (⇧⌥⌘G)") {
                model.openGraph(local: true)
            }
            .disabled(model.openDocument == nil)
            PlainIconButton(systemImage: "sidebar.right", help: "Hide Inspector (⌥⌘I)", action: toggleInspector)
                .padding(.trailing, 8)
        }
        .padding(.top, 2 * TitleRow.centerY - TitleRow.height)
        .frame(height: TitleRow.height)
        .background(Color.primary.opacity(0.045))
    }
}

/// Keeps the inspector in step with the active document, its text and the
/// index. A view of its own, so a keystroke re-evaluates only this.
private struct InspectorUpdater: View {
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

/// A titled section that folds; whether it's folded is remembered.
struct InspectorSection<Content: View, Accessory: View>: View {
    let title: String
    var count: Int?
    @AppStorage private var isCollapsed: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let accessory: () -> Accessory

    init(_ title: String, id: String, count: Int? = nil,
         @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.count = count
        _isCollapsed = AppStorage(wrappedValue: false, "inspector.\(id).collapsed")
        self.content = content
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { isCollapsed.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                            .frame(width: 10)
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                        if let count {
                            Text("\(count)")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(isCollapsed ? "collapsed" : "expanded")")
                accessory()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
            if !isCollapsed {
                content()
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            }
        }
    }
}

/// A short line of tertiary text, for a section with nothing to show.
struct InspectorPlaceholder: View {
    let text: String

    init(_ text: String) { self.text = text }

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
