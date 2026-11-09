import SwiftUI

/// A one-line notice above the editor with optional actions.
struct EditorBanner<Actions: View>: View {
    let systemImage: String
    let tint: Color
    let message: LocalizedStringKey
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(message)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(tint.opacity(0.1))
        .overlay(alignment: .bottom) { Divider() }
    }
}
