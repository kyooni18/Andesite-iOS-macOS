import SwiftUI

/// A one-line notice above the editor with optional actions.
struct EditorBanner<Actions: View>: View {
    let systemImage: String
    let tint: Color
    let message: LocalizedStringKey
    @ViewBuilder let actions: Actions

    var body: some View {
        #if os(iOS)
        // A phone is too narrow for the message and its buttons side by side.
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if Actions.self != EmptyView.self {
                HStack(spacing: 8) { actions }
                    .buttonStyle(.bordered)
            }
        }
        .font(.footnote)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1))
        .overlay(alignment: .bottom) { Divider() }
        #else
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
        #endif
    }
}
