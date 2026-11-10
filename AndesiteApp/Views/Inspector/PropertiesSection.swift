import SwiftUI
import AndesiteCore

/// The note's frontmatter as typed fields. Each change rewrites only that
/// property's lines in the editor's text (unsaved edits included), which
/// then saves like typing does; see `VaultModel.editFrontmatter`.
struct PropertiesSection: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    let document: OpenDocument
    @State private var isAdding = false

    var body: some View {
        let analysis = inspector.analysis
        InspectorSection("Properties", id: "properties", count: analysis.properties.isEmpty ? nil : analysis.properties.count) {
            VStack(alignment: .leading, spacing: 2) {
                if analysis.frontmatterState == "invalid" {
                    Label("The properties aren’t valid YAML, so they can only be edited in the text.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .help(analysis.diagnostic ?? "")
                } else if analysis.properties.isEmpty && !isAdding {
                    InspectorPlaceholder("No properties")
                }
                ForEach(analysis.properties, id: \.name) { property in
                    PropertyRow(property: property, documentID: document.id)
                }
                if isAdding {
                    NewPropertyRow(existing: Set(analysis.properties.map { $0.name.lowercased() })) { name, kind in
                        isAdding = false
                        guard let name else { return }
                        Task { await model.setProperty(name, to: kind.initialValue(), of: document.id) }
                    }
                }
            }
        } accessory: {
            Button { isAdding = true } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Add a property")
            .disabled(analysis.frontmatterState == "invalid" || isAdding)
        }
    }
}

/// One property: its type (a menu to change it), its name and its value,
/// with a native control for the type.
private struct PropertyRow: View {
    @Environment(VaultModel.self) private var model
    let property: NoteProperty
    let documentID: Data
    @State private var isHovering = false

    private var kind: PropertyKind? { PropertyKind(property) }

    #if os(macOS)
    private static let hasPointer = true
    #else
    private static let hasPointer = false
    #endif

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            typeMenu
            CommitField(text: property.name, prompt: "name") { name in
                guard let kind, let value = PropertyFormat.propertyValue(property.value, kind: kind) else { return }
                Task { await model.renameProperty(property.name, to: name, value: value, of: documentID) }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 84, alignment: .leading)
            .disabled(kind == nil)
            valueEditor
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                set(nil)
            } label: {
                Image(systemName: "minus.circle").font(.system(size: Self.hasPointer ? 11 : 15))
                    .frame(minWidth: Self.hasPointer ? 0 : 36, minHeight: Self.hasPointer ? 0 : 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            // With a pointer it appears on hover; on touch there is no
            // hover, so it is always there (never an invisible target).
            .opacity(isHovering || !Self.hasPointer ? 1 : 0)
            .help("Remove “\(property.name)”")
            .accessibilityLabel("Remove \(property.name)")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(isHovering ? 0.04 : 0)))
        .onHover { isHovering = $0 }
        // The − button shows on hover; the menu reaches it without a pointer.
        .contextMenu { Button("Remove “\(property.name)”") { set(nil) } }
    }

    private var typeMenu: some View {
        Menu {
            ForEach(PropertyKind.allCases) { option in
                Button {
                    set(option.converting(property.value))
                } label: {
                    Label(option.title, systemImage: option.symbol)
                }
                .disabled(option == kind)
            }
        } label: {
            Image(systemName: kind?.symbol ?? "curlybraces")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 14)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(kind.map { "\($0.title) — click to change the type" } ?? "A nested value; edit it in the text")
        .disabled(kind == nil)
    }

    @ViewBuilder private var valueEditor: some View {
        switch kind {
        case .checkbox:
            Toggle("", isOn: Binding(get: { property.value == .bool(true) }, set: { set(.bool($0)) }))
                .checkboxStyle()
                .labelsHidden()
        case .date, .datetime:
            let time = kind == .datetime
            DatePicker("", selection: Binding(
                get: { PropertyFormat.date(from: PropertyFormat.text(property.value)) ?? Date() },
                set: { set(.date(PropertyFormat.string(from: $0, time: time))) }),
                       displayedComponents: time ? [.date, .hourAndMinute] : [.date])
                .labelsHidden()
                .fieldDatePickerStyle()
                .controlSize(.small)
        case .list:
            ListValueEditor(items: PropertyFormat.items(property.value)) { set(.list($0)) }
        case .number, .text:
            CommitField(text: PropertyFormat.text(property.value), prompt: kind == .number ? "0" : "empty") { text in
                guard let kind, let value = PropertyFormat.value(fromText: text, kind: kind) else { return }
                set(value)
            }
            .font(.system(size: 12))
        case nil:
            Text(PropertyFormat.text(property.value))
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private func set(_ value: PropertyValue?) {
        let name = property.name
        Task { await model.setProperty(name, to: value, of: documentID) }
    }
}

/// A list value as removable items and a field to add one.
private struct ListValueEditor: View {
    let items: [String]
    let change: ([String]) -> Void
    @State private var newItem = ""

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 3) {
                    Text(item).lineLimit(1)
                    Button {
                        var remaining = items
                        remaining.remove(at: index)
                        change(remaining)
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Remove \(item)")
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            TextField("", text: $newItem, prompt: Text("add"))
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .frame(width: 60)
                .onSubmit {
                    let item = newItem.trimmingCharacters(in: .whitespaces)
                    newItem = ""
                    if !item.isEmpty { change(items + [item]) }
                }
        }
    }
}

/// A plain text field that reports its text when Return is pressed or it
/// loses focus, and otherwise follows `text` as it changes elsewhere.
struct CommitField: View {
    let text: String
    var prompt = ""
    let commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $draft, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .lineLimit(1)
            .focused($isFocused)
            .onAppear { draft = text }
            .onChange(of: text) { _, value in if !isFocused { draft = value } }
            .onSubmit { send() }
            .onChange(of: isFocused) { _, focused in if !focused { send() } }
            .onEscape {
                draft = text
                isFocused = false
            }
    }

    private func send() {
        if draft != text { commit(draft) }
    }
}

/// Naming a new property and choosing its type.
private struct NewPropertyRow: View {
    let existing: Set<String>
    /// Called with the name (nil to cancel) and the type.
    let done: (String?, PropertyKind) -> Void
    @State private var name = ""
    @State private var kind = PropertyKind.text
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Picker("", selection: $kind) {
                ForEach(PropertyKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            TextField("", text: $name, prompt: Text("Property name"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .focused($isFocused)
                .onSubmit(commit)
                .onEscape { done(nil, kind) }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .onAppear { isFocused = true }
        .help(isTaken ? "The note already has “\(name)”" : "")
    }

    private var isTaken: Bool { existing.contains(name.trimmingCharacters(in: .whitespaces).lowercased()) }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        done(trimmed.isEmpty || isTaken ? nil : trimmed, kind)
    }
}
