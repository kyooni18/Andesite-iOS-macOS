import SwiftUI

/// The sidebar's bottom bar: the vault picker, and settings at the right end.
struct VaultBar: View {
    var body: some View {
        HStack(spacing: 6) {
            VaultMenu()
            Spacer(minLength: 0)
            SyncFailureIndicator()
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(IconHoverFill())
            .help("Settings")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 40)
        .overlay(alignment: .top) { Divider() }
    }
}
