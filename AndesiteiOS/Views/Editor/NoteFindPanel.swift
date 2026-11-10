import SwiftUI
import AndesiteMarkdownUI

/// A nonmodal search surface over the note. Focus stays here as matches move.
struct NoteFindPanel: View {
    let navigator: MarkdownEditorNavigator
    @Binding var query: String
    @Binding var replacement: String
    @Binding var replacesText: Bool
    let isReading: Bool
    let noteText: String
    let close: () -> Void
    @State private var current = 0
    @State private var total = 0
    @FocusState private var field: Field?
    private enum Field { case find, replace }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find in Note", text: $query)
                    .focused($field, equals: .find)
                    .accessibilityLabel("Find in Note")
                    .submitLabel(.search)
                    .onSubmit { search(step: 1) }
                Button {
                    field = nil
                    close()
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close Search")
            }
            HStack(spacing: 4) {
                if !isReading {
                    Button { replacesText.toggle() } label: {
                        Label("Replace", systemImage: replacesText ? "chevron.up" : "chevron.down")
                            .font(.subheadline)
                            .frame(minHeight: 44)
                    }
                    .accessibilityValue(replacesText ? Text("Expanded") : Text("Collapsed"))
                }
                Spacer(minLength: 0)
                Text(query.isEmpty ? "" : total == 0 ? String(localized: "No matches") : "\(current) / \(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Search Results")
                Button { search(step: -1) } label: {
                    Image(systemName: "chevron.up").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous Match")
                .disabled(total == 0)
                Button { search(step: 1) } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next Match")
                .disabled(total == 0)
            }
            if replacesText && !isReading {
                Divider()
                TextField("Replace With", text: $replacement)
                    .focused($field, equals: .replace)
                    .accessibilityLabel("Replace With")
                    .frame(minHeight: 44)
                HStack(spacing: 16) {
                    Spacer(minLength: 0)
                    Button("Replace") { replace(all: false) }
                    Button("Replace All") { replace(all: true) }
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .disabled(total == 0 || query.isEmpty)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        .padding(12)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            navigator.reserveFindPanel(height: height)
        }
        .task {
            field = .find
            search()
        }
        .onChange(of: query) { search() }
        .onChange(of: noteText) { search() }
        .onDisappear { navigator.closeFind() }
    }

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
