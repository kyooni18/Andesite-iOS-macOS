import SwiftUI

/// The path is relative to the vault; the vault's name belongs in the sidebar.
struct NotePathBar: View {
    let path: String

    var body: some View {
        Text(verbatim: (path.hasSuffix(".md") ? String(path.dropLast(3)) : path).replacingOccurrences(of: "/", with: " / "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .padding(.horizontal, 16)
            .accessibilityLabel("Note path")
            .accessibilityValue(path)
    }
}
