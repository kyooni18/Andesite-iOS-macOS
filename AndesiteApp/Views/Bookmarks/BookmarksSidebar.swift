import SwiftUI
import AndesiteCore

/// The Mac sidebar's Bookmarks view, as Obsidian's Bookmarks tab:
/// bookmark the active tab, add a group, and the list. Files and folders
/// dragged in from elsewhere in the window are bookmarked.
struct BookmarksSidebar: View {
    @Environment(VaultModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                PlainIconButton(systemImage: model.isBookmarked() ? "bookmark.fill" : "bookmark",
                                help: model.isBookmarked() ? "Remove Bookmark of the Active Tab (⌘D)" : "Bookmark the Active Tab (⌘D)") {
                    model.toggleBookmark()
                }
                .disabled(!model.canBookmark())
                PlainIconButton(systemImage: "folder.badge.plus", help: "New Bookmark Group") {
                    model.bookmarks.isCreatingGroup = true
                }
                Spacer(minLength: 0)
                PlainIconButton(systemImage: "arrow.down.right.and.arrow.up.left", help: "Collapse All") {
                    model.bookmarks.expandedGroups = []
                }
                .disabled(model.bookmarks.expandedGroups.isEmpty)
            }
            .disabled(model.vaultURL == nil)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(height: 40)
            Divider()
            ScrollView {
                BookmarkRows { bookmark, inNewTab in
                    Task { await model.openBookmark(bookmark, inNewTab: inNewTab) }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.visible)
            .background(isTargeted ? Color.primary.opacity(0.04) : .clear)
            // Dropped on empty space: at the end of the list.
            .dropDestination(for: String.self) { items, _ in
                var handled = false
                for item in items where !BookmarkDrag.isBookmark(item) {
                    if let bookmark = model.bookmark(forDraggedPath: item) { model.bookmarks.add(bookmark); handled = true }
                }
                for item in items where BookmarkDrag.isBookmark(item) {
                    let key = String(item.dropFirst(BookmarkDrag.prefix.count))
                    if let dragged = model.bookmarks.list.all.first(where: { $0.key == key }) {
                        model.bookmarks.move(dragged, into: nil)
                        handled = true
                    }
                }
                return handled
            } isTargeted: { isTargeted = $0 }
            .overlay { emptyMessage }
        }
        .task(id: model.vaultSession) { await model.bookmarks.reload() }
    }

    @ViewBuilder private var emptyMessage: some View {
        if model.vaultURL != nil, model.bookmarks.isEmpty {
            VStack(spacing: 6) {
                Text("No Bookmarks").font(.system(size: 13, weight: .medium))
                Text("Bookmark notes, headings, folders, searches and the graph to keep them here.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
            .padding(24)
            .allowsHitTesting(false)
        }
    }
}
