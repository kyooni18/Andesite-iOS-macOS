import SwiftUI
import AndesiteCore

/// Searches the vault's notes as you type; click a result to open it
/// (⌘-click: new tab).
struct SearchSidebar: View {
    @Environment(VaultModel.self) private var model
    @State private var query = ""
    @State private var hits: [SearchIndexHit] = []
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("", text: $query, prompt: Text("Search notes"))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                .padding(.horizontal, 10)
                .frame(height: 34)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(hits, id: \.entryID) { hit in
                        SearchResultRow(hit: hit)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.visible)
            .overlay { emptyMessage }
        }
        .disabled(model.vaultURL == nil)
        .onAppear { isFocused = true }
        .task(id: query) {
            // Wait for a pause in typing before asking the index.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            hits = await model.search(query)
        }
    }

    @ViewBuilder private var emptyMessage: some View {
        if hits.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("No results")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// One search result: the note's title and where it is.
private struct SearchResultRow: View {
    @Environment(VaultModel.self) private var model
    let hit: SearchIndexHit
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(hit.title.isEmpty ? hit.path : hit.title)
                .font(.system(size: 13))
                .lineLimit(1)
            Text(hit.path)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(background))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            model.open(hit.entryID, inNewTab: NSEvent.modifierFlags.contains(.command))
        }
    }

    private var background: AnyShapeStyle {
        if model.openDocument?.id == hit.entryID { return AnyShapeStyle(.tint.opacity(0.25)) }
        return AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))
    }
}
