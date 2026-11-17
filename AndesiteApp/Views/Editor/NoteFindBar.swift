#if os(macOS)
import SwiftUI
import AndesiteMarkdownUI

/// Find and replace inside the open note (⌘F): a floating bar over the
/// page's top-right corner. Return and ⇧Return step through matches, Esc closes.
struct NoteFindBar: View {
    let navigator: MarkdownEditorNavigator
    let noteText: String
    let isEditable: Bool
    let close: () -> Void
    @State private var query = ""
    @State private var replacement = ""
    @State private var replaces = false
    @State private var current = 0
    @State private var total = 0
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Field { case find, replace }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                if isEditable {
                    Button { replaces.toggle() } label: {
                        Image(systemName: replaces ? "chevron.down" : "chevron.right").frame(width: 14)
                    }
                    .help("Show Replace")
                }
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find in Note", text: $query)
                        .textFieldStyle(.plain)
                        .focused($field, equals: .find)
                        .onSubmit { search(step: NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
                    if !query.isEmpty {
                        Text(total == 0 ? String(localized: "No matches") : "\(current) / \(total)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: current)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                Button { search(step: -1) } label: { Image(systemName: "chevron.up") }
                    .help("Previous Match")
                    .disabled(total == 0)
                Button { search(step: 1) } label: { Image(systemName: "chevron.down") }
                    .help("Next Match")
                    .disabled(total == 0)
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .help("Close Search")
            }
            if replaces && isEditable {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary).frame(width: 14)
                    TextField("Replace With", text: $replacement)
                        .textFieldStyle(.plain)
                        .focused($field, equals: .replace)
                        .onSubmit { replace(all: false) }
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                    Button("Replace") { replace(all: false) }
                    Button("Replace All") { replace(all: true) }
                }
                .disabled(total == 0)
            }
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .padding(8)
        .frame(width: replaces ? 400 : 330)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: replaces)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .padding(10)
        .onExitCommand(perform: dismiss)
        .task { field = .find; search() }
        .onChange(of: query) { search() }
        .onChange(of: noteText) { search() }
        .onDisappear { navigator.closeFind() }
    }

    private func dismiss() { close() }

    private func search(step: Int = 0) {
        let result = navigator.find(query, step: step)
        current = result.current
        total = result.total
    }

    private func replace(all: Bool) {
        let result = navigator.replaceMatch(query, with: replacement, all: all)
        current = result.current
        total = result.total
    }
}
#endif
