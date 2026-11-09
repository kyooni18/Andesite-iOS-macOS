import SwiftUI

/// The note's tags, from the text being edited. Tags in the `tags`
/// property are filled and can be removed; tags written in the text are
/// outlined, since they belong to the prose. Clicking a tag lists the notes
/// that have it (in the search sidebar); a nested tag shows its parents too.
struct TagsSection: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    let document: OpenDocument
    @State private var isAdding = false
    @State private var newTag = ""
    @State private var suggestions: [String] = []
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let tags = inspector.analysis.tags
        InspectorSection("Tags", id: "tags", count: tags.isEmpty ? nil : tags.count) {
            VStack(alignment: .leading, spacing: 6) {
                if tags.isEmpty && !isAdding {
                    InspectorPlaceholder("No tags")
                }
                FlowLayout(spacing: 5) {
                    ForEach(tags) { tag in
                        InspectorTagPill(tag: tag, show: { model.tagFilter = $0 },
                                         remove: canEdit ? { Task { await model.removeTag(tag.name, from: document.id) } } : nil)
                    }
                    if isAdding { field }
                }
                .padding(.horizontal, 6)
            }
        } accessory: {
            Button { startAdding() } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(canEdit ? "Add a tag to the note’s properties" : "The note’s properties aren’t valid YAML")
            .disabled(!canEdit)
        }
    }

    private var canEdit: Bool { inspector.analysis.frontmatterState != "invalid" }

    private var field: some View {
        TextField("", text: $newTag, prompt: Text("tag"))
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .frame(width: 110)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().strokeBorder(.tint, lineWidth: 1))
            .focused($fieldFocused)
            .onSubmit(add)
            .onEscape { isAdding = false }
            .onChange(of: fieldFocused) { _, focused in if !focused { add() } }
            #if os(macOS)
            .textInputSuggestions(matching, id: \.self) { Text($0).textInputCompletion($0) }
            #else
            .overlay(alignment: .topLeading) { suggestionRow.offset(y: 30) }
            #endif
    }

    #if os(iOS)
    /// iOS has no completion menu: matching tags as buttons under the field.
    private var suggestionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(matching, id: \.self) { tag in
                    Button("#" + tag) {
                        newTag = tag
                        add()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .frame(width: 260, alignment: .leading)
    }
    #endif

    /// Tags already in the vault that start with what's typed.
    private var matching: [String] {
        let typed = newTag.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: ["#"]).lowercased()
        let present = Set(inspector.analysis.tags.map(\.canonical))
        return suggestions.filter { !present.contains($0.lowercased()) && (typed.isEmpty || $0.lowercased().hasPrefix(typed)) }
            .prefix(8).map { $0 }
    }

    private func startAdding() {
        newTag = ""
        isAdding = true
        fieldFocused = true
        Task { suggestions = await model.vaultTags() }
    }

    private func add() {
        guard isAdding else { return }
        isAdding = false
        let tag = newTag.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: ["#"])
        guard !tag.isEmpty else { return }
        Task { await model.addTag(tag, to: document.id) }
    }
}

/// One tag. A nested tag (`project/sub`) shows each level; clicking a
/// level lists the notes under it.
struct InspectorTagPill: View {
    let tag: NoteAnalysis.Tag
    let show: (String) -> Void
    var remove: (() -> Void)?
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 2) {
            let parts = tag.components
            ForEach(parts.indices, id: \.self) { index in
                if index > 0 { Text("/").foregroundStyle(.tint.opacity(0.5)) }
                Button((index == 0 ? "#" : "") + parts[index]) {
                    show(parts[...index].joined(separator: "/"))
                }
                .buttonStyle(.plain)
                .help("Show notes tagged “\(parts[...index].joined(separator: "/"))”")
            }
            if let remove, tag.isProperty, isHovering {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
                .help("Remove “\(tag.name)” from the note’s properties")
                .accessibilityLabel("Remove \(tag.name)")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .foregroundStyle(.tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background {
            if tag.isProperty {
                Capsule().fill(.tint.opacity(0.14))
            } else {
                Capsule().strokeBorder(.tint.opacity(0.45), lineWidth: 1)
            }
        }
        .contentShape(Capsule())
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Show Notes Tagged “\(tag.name)”") { show(tag.name) }
            if let remove, tag.isProperty { Button("Remove from Properties", action: remove) }
        }
        .help(tag.isProperty ? "In the note’s tags property" : "Written in the text")
    }
}

/// Lays views out left to right, wrapping onto new lines, like words.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [], current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty && current.width + spacing + size.width > width {
                rows.append(current)
                current = Row()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
