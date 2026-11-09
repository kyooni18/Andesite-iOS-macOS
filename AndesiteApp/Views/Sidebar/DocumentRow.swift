import SwiftUI
import AndesiteCore

/// One document in the sidebar: its name, and its folder when it has one.
struct DocumentRow: View {
    let document: IndexedDocument

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(document.displayTitle)
                    .lineLimit(1)
                if let folder = document.folder {
                    Text(folder)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
        } icon: {
            Image(systemName: "doc.text")
        }
        .help(document.path)
    }
}
