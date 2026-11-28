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
    var reservesBottomSpace = true
    let close: () -> Void
    @State private var current = 0
    @State private var total = 0
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Field { case find, replace }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find in Note", text: $query)
                        .focused($field, equals: .find)
                        .accessibilityLabel("Find in Note")
                        .submitLabel(.search)
                        .onSubmit { search(step: 1) }
                    if !query.isEmpty {
                        Button { query = ""; field = .find } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Clear Search")
                    }
                }
                .modifier(SearchInputSurface(focused: field == .find))
                Button {
                    field = nil
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close Search")
            }
            HStack(spacing: 8) {
                if !isReading {
                    Button { replacesText.toggle() } label: {
                        Label("Replace", systemImage: replacesText ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .foregroundStyle(replacesText ? Color.accentColor : .secondary)
                    .accessibilityValue(replacesText ? Text("Expanded") : Text("Collapsed"))
                }
                Spacer(minLength: 0)
                Text(query.isEmpty ? "" : total == 0 ? String(localized: "No matches") : "\(current) / \(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: current)
                    .accessibilityLabel("Search Results")
                    .accessibilityValue(query.isEmpty ? "" : total == 0 ? String(localized: "No matches") : "\(current) / \(total)")
                HStack(spacing: 0) {
                    Button { search(step: -1) } label: {
                        Image(systemName: "chevron.up").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Previous Match")
                    Button { search(step: 1) } label: {
                        Image(systemName: "chevron.down").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Next Match")
                }
                .font(.system(size: 14, weight: .semibold))
                .disabled(total == 0)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if replacesText && !isReading {
                Divider().padding(.vertical, 2).transition(.opacity)
                HStack(spacing: 8) {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                    TextField("Replace With", text: $replacement)
                        .focused($field, equals: .replace)
                        .accessibilityLabel("Replace With")
                        .submitLabel(.done)
                    if !replacement.isEmpty {
                        Button { replacement = ""; field = .replace } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Clear Replacement")
                    }
                }
                .modifier(SearchInputSurface(focused: field == .replace))
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button("Replace") { replace(all: false) }
                        .buttonStyle(ReplaceButtonStyle(prominent: false))
                    Button("Replace All") { replace(all: true) }
                        .buttonStyle(ReplaceButtonStyle(prominent: true))
                }
                .font(.subheadline.weight(.medium))
                .controlSize(.regular)
                .disabled(total == 0 || query.isEmpty)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: replacesText)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .buttonStyle(.plain)
        .padding(12)
        .frame(maxWidth: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        .padding(12)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if reservesBottomSpace { navigator.reserveFindPanel(height: height) }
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

/// Replace buttons that stay legible when there is nothing to replace: the
/// system's bordered styles fade to near-invisible when disabled.
private struct ReplaceButtonStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isEnabled ? (prominent ? Color.white : Color.primary) : Color.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isEnabled && prominent ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
