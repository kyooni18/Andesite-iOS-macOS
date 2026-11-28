import SwiftUI

/// The same quiet input treatment for vault search and in-note search.
struct SearchInputSurface: ViewModifier {
    var focused: Bool
    var onSecondaryBackground: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .font(.subheadline)
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(minHeight: 44)
            .background(
                Color(uiColor: onSecondaryBackground ? .tertiarySystemBackground : .tertiarySystemFill),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.04), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: focused)
    }
}
