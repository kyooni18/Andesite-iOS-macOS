import SwiftUI
import AndesiteMarkdownUI

/// Settings ▸ Editor ▸ Keyboard Toolbar: what is on the bar above the
/// keyboard, in what order, and how the popups behave. Changes are saved
/// at once and an open keyboard picks them up.
struct KeyboardToolbarSettingsView: View {
    @State private var layout = KeyboardToolbarStore.load()

    var body: some View {
        List {
            Section {
                ForEach(layout.entries, id: \.self) { entry in
                    switch entry {
                    case .group(let group):
                        NavigationLink {
                            ToolbarGroupSettingsView(group: group, layout: $layout)
                        } label: {
                            EntryLabel(title: entry.title, symbol: entry.symbol,
                                       detail: "\(layout.actions(in: group).count)")
                        }
                    case .action:
                        EntryLabel(title: entry.title, symbol: entry.symbol, detail: nil)
                    }
                }
                .onMove { layout.entries.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { layout.entries.remove(atOffsets: $0) }
            } header: {
                Text("Toolbar")
            } footer: {
                Text("Buttons with a number open a second row of options. Tap Edit to reorder or remove buttons.")
            }

            if !layout.hiddenEntries.isEmpty {
                Section("Not on the Toolbar") {
                    ForEach(layout.hiddenEntries, id: \.self) { entry in
                        Button { withAnimation { layout.show(entry) } } label: {
                            AddLabel(title: entry.title, symbol: entry.symbol)
                        }
                    }
                }
            }

            Section {
                Stepper(value: $layout.shortcutCount, in: 0...KeyboardToolbarLayout.maxShortcuts) {
                    LabeledContent("Recent Shortcuts", value: layout.shortcutCount == 0 ? String(localized: "Off") : "\(layout.shortcutCount)")
                }
                Toggle("Keep Second Row Open", isOn: $layout.popupStaysOpen)
            } header: {
                Text("Behavior")
            } footer: {
                Text("The most recently used options from the second rows are pinned at the left of the toolbar, so a repeat is one tap. With the second row kept open, tap its button again to close it; otherwise it closes after each choice. Holding a button opens its second row too.")
            }

            Section {
                Button("Reset to Default", role: .destructive) { withAnimation { layout.reset() } }
            }
        }
        .navigationTitle("Keyboard Toolbar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .onChange(of: layout) { _, new in KeyboardToolbarStore.save(new) }
    }
}

/// The options in one popup: which are shown and in what order.
private struct ToolbarGroupSettingsView: View {
    let group: ToolbarGroup
    @Binding var layout: KeyboardToolbarLayout

    var body: some View {
        List {
            Section {
                ForEach(layout.actions(in: group), id: \.self) { action in
                    ActionLabel(action: action)
                }
                .onMove { source, destination in
                    var actions = layout.actions(in: group)
                    actions.move(fromOffsets: source, toOffset: destination)
                    layout.setActions(actions, in: group)
                }
                .onDelete { offsets in
                    var actions = layout.actions(in: group)
                    actions.remove(atOffsets: offsets)
                    layout.setActions(actions, in: group)
                }
            } header: {
                Text("Second Row")
            } footer: {
                Text("Drag to reorder. The most recently used option is also pinned to the toolbar.")
            }
            if !layout.hiddenActions(in: group).isEmpty {
                Section("Not in the Second Row") {
                    ForEach(layout.hiddenActions(in: group), id: \.self) { action in
                        Button { withAnimation { layout.show(action) } } label: {
                            AddLabel(title: action.title, symbol: action.symbol, text: action.label)
                        }
                    }
                }
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, .constant(.active))
    }
}

private struct EntryLabel: View {
    let title: String
    let symbol: String?
    let detail: String?

    var body: some View {
        HStack {
            Image(systemName: symbol ?? "textformat").frame(width: 28).foregroundStyle(.secondary)
            Text(title)
            if let detail {
                Spacer()
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ActionLabel: View {
    let action: ToolbarAction

    var body: some View {
        HStack {
            glyph.frame(width: 36).foregroundStyle(.secondary)
            Text(action.title)
        }
    }

    @ViewBuilder private var glyph: some View {
        if let symbol = action.symbol {
            Image(systemName: symbol)
        } else {
            Text(action.label).font(.system(.subheadline, design: .monospaced, weight: .semibold))
        }
    }
}

private struct AddLabel: View {
    let title: String
    let symbol: String?
    var text = ""

    var body: some View {
        HStack {
            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
            if let symbol {
                Image(systemName: symbol).frame(width: 28).foregroundStyle(.secondary)
            } else if !text.isEmpty {
                Text(text).font(.system(.subheadline, design: .monospaced, weight: .semibold))
                    .frame(width: 28).foregroundStyle(.secondary)
            }
            Text(title).foregroundStyle(.primary)
        }
    }
}
