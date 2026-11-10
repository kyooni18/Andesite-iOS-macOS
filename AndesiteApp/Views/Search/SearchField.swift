import SwiftUI

/// The rounded search field with a case-sensitivity toggle and a clear
/// button, and an options menu beside it.
struct SearchField: View {
    @Binding var query: String
    @Binding var caseSensitive: Bool
    let allCollapsed: Bool
    let setAllCollapsed: (Bool) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("", text: $query, prompt: Text("Search"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($isFocused)
                    .onExitCommand { query = "" }
                Button {
                    caseSensitive.toggle()
                } label: {
                    Text("Aa")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(caseSensitive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: 24, height: 20)
                        .background(RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(caseSensitive ? 0.1 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(caseSensitive ? "Match Case: On" : "Match Case: Off")
                if !query.isEmpty {
                    Button {
                        query = ""
                        isFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Clear")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.07)))

            Menu {
                Button(allCollapsed ? "Expand All Results" : "Collapse All Results") {
                    setAllCollapsed(!allCollapsed)
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .modifier(IconHoverFill())
            .help("Search Options")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .onAppear { isFocused = true }
    }
}
