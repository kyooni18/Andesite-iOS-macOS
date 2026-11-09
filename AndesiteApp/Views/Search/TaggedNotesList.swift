import SwiftUI
import AndesiteCore

/// The notes with one tag, shown in the search sidebar after a `#tag` is
/// clicked in the editor. The × returns to text search.
struct TaggedNotesList: View {
    @Environment(VaultModel.self) private var model
    let tag: String
    @State private var notes: [IndexedDocument] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TagPill(tag: tag)
                Text(notes.count == 1 ? "1 note" : "\(notes.count) notes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                PlainIconButton(systemImage: "xmark.circle.fill", help: "Clear Tag") { model.tagFilter = nil }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(notes, id: \.id) { note in
                        Button {
                            model.open(note.id, inNewTab: NSEvent.modifierFlags.contains(.command))
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(note.displayTitle).font(.system(size: 13))
                                if let folder = note.folder {
                                    Text(folder).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(note.id == model.openDocument?.id ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
            }
        }
        .task(id: tag) { notes = await model.notes(taggedWith: tag) }
    }
}
