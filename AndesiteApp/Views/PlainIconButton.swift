import SwiftUI

/// An icon-only button with no bezel or glass; a faint fill on hover.
struct PlainIconButton: View {
    let systemImage: String
    let help: LocalizedStringKey
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(isHovering && isEnabled ? 0.08 : 0)))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(isFocused && isEnabled ? Color.accentColor : .clear, lineWidth: 2)
                }
                .opacity(isEnabled ? 1 : 0.35)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .accessibilityLabel(Text(help))
        .help(help)
    }
}

/// The same faint hover fill for icon-sized menus and links, which can't
/// be a `PlainIconButton`.
struct IconHoverFill: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(isHovering ? 0.08 : 0)))
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}
