import SwiftUI

/// The active document's location in the vault, as "Folder / Note".
/// History controls live in the persistent tab bar, not in document content.
struct PathBar: View {
    let document: OpenDocument

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(components.enumerated()), id: \.offset) { index, component in
                if index > 0 {
                    Text("/").foregroundStyle(.tertiary)
                }
                Text(component)
                    .foregroundStyle(index == components.count - 1 ? .primary : .secondary)
                    .lineLimit(1)
            }
        }
        .font(.system(size: 12.5))
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .help(document.path)
    }

    private var components: [String] {
        let folders = document.path.split(separator: "/").dropLast().map(String.init)
        return folders + [document.title]
    }
}
