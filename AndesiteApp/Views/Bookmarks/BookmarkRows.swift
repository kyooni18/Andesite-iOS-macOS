import SwiftUI
import AndesiteCore

/// The bookmarks as an indented list, shared by the Mac sidebar and the iOS
/// drawer: groups fold open, a click opens the bookmark, and rows are
/// dragged to reorder or into groups. Files and folders dragged in from the
/// tree are bookmarked where they're dropped.
struct BookmarkRows: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Opens a bookmark (in a new tab when asked).
    let open: (Bookmark, Bool) -> Void

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(rows, id: \.bookmark.key) { row in
                BookmarkRow(row: row, open: open)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.bookmarks.expandedGroups)
    }

    private var rows: [BookmarkRowInfo] {
        var result: [BookmarkRowInfo] = []
        func walk(_ items: [Bookmark], depth: Int, parent: Bookmark?) {
            for (index, item) in items.enumerated() {
                result.append(BookmarkRowInfo(bookmark: item, depth: depth, parent: parent, index: index))
                if item.kind == .group, model.bookmarks.expandedGroups.contains(item.key) {
                    walk(item.items ?? [], depth: depth + 1, parent: item)
                }
            }
        }
        walk(model.bookmarks.list.items, depth: 0, parent: nil)
        return result
    }
}

struct BookmarkRowInfo {
    let bookmark: Bookmark
    let depth: Int
    /// The group it's in (nil: the top level) and its place there.
    let parent: Bookmark?
    let index: Int
}

/// What a dragged bookmark carries (other strings are tree paths).
enum BookmarkDrag {
    static let prefix = "andesite-bookmark:"
    static func payload(_ bookmark: Bookmark) -> String { prefix + bookmark.key }
    static func isBookmark(_ string: String) -> Bool { string.hasPrefix(prefix) }
}

/// A tab being dragged within the tab strip.
enum TabDrag {
    static let prefix = "andesite-tab:"
    static func payload(_ id: UUID) -> String { prefix + id.uuidString }
    static func id(_ string: String) -> UUID? {
        string.hasPrefix(prefix) ? UUID(uuidString: String(string.dropFirst(prefix.count))) : nil
    }
}

private struct BookmarkRow: View {
    #if os(iOS)
    static let height: CGFloat = 44
    static let indent: CGFloat = 18
    #else
    static let height: CGFloat = 24
    static let indent: CGFloat = 14
    #endif

    @Environment(VaultModel.self) private var model
    let row: BookmarkRowInfo
    let open: (Bookmark, Bool) -> Void
    @State private var isHovering = false
    @State private var isTargeted = false

    private var bookmark: Bookmark { row.bookmark }
    private var isGroup: Bool { bookmark.kind == .group }
    private var isExpanded: Bool { model.bookmarks.expandedGroups.contains(bookmark.key) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 12)
                .opacity(isGroup ? 1 : 0)
            if !isGroup {
                Image(systemName: bookmark.systemImage)
                    .font(.system(size: iconSize))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
            }
            Text(bookmark.displayName)
                #if os(iOS)
                .font(.body)
                #else
                .font(.system(size: 13))
                #endif
                .foregroundStyle(isMissing ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4 + CGFloat(row.depth) * Self.indent)
        .padding(.trailing, 6)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 5).fill(highlight).padding(.vertical, 1))
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering } }
        .onTapGesture(perform: activate)
        .help(helpText)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { activate() }
        .accessibilityValue(isGroup ? (isExpanded ? Text("Expanded") : Text("Collapsed")) : Text(""))
        .draggable(BookmarkDrag.payload(bookmark)) {
            Label(bookmark.displayName, systemImage: bookmark.systemImage)
                .font(.system(size: 13))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .dropDestination(for: String.self) { items, _ in
            drop(items)
        } isTargeted: { isTargeted = $0 }
        .contextMenu { menu }
        .padding(.horizontal, 6)
    }

    private var iconSize: CGFloat {
        #if os(iOS)
        15
        #else
        11.5
        #endif
    }

    /// A file or note that isn't in the vault (deleted, or not synced yet).
    private var isMissing: Bool {
        guard bookmark.kind == .file, let path = bookmark.path else { return false }
        return !model.documents.contains { $0.path == path } && !model.files.contains { $0.path == path }
    }

    private var isOpen: Bool {
        guard bookmark.kind == .file, bookmark.subpath == nil, let path = bookmark.path else { return false }
        return model.openDocument?.path == path
    }

    private var highlight: AnyShapeStyle {
        if isTargeted || isOpen { return AnyShapeStyle(.tint.opacity(0.25)) }
        return AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))
    }

    private var helpText: String {
        switch bookmark.kind {
        case .file, .folder: return (bookmark.path ?? "") + (bookmark.subpath ?? "")
        case .search: return bookmark.query ?? ""
        case .url: return bookmark.url ?? ""
        default: return bookmark.displayName
        }
    }

    private func activate() {
        if isGroup {
            if model.bookmarks.expandedGroups.remove(bookmark.key) == nil { model.bookmarks.expandedGroups.insert(bookmark.key) }
            return
        }
        #if os(macOS)
        open(bookmark, NSEvent.modifierFlags.contains(.command))
        #else
        open(bookmark, false)
        #endif
    }

    /// Dropped on a group: into it, at the end. On a bookmark: before it.
    private func drop(_ items: [String]) -> Bool {
        let bookmarks = model.bookmarks
        let (group, index): (Bookmark?, Int?) = isGroup ? (bookmark, nil) : (row.parent, row.index)
        var handled = false
        for item in items {
            if BookmarkDrag.isBookmark(item) {
                let key = String(item.dropFirst(BookmarkDrag.prefix.count))
                guard let dragged = bookmarks.list.all.first(where: { $0.key == key }), dragged != bookmark else { continue }
                bookmarks.move(dragged, into: group, at: index)
                handled = true
            } else if let new = model.bookmark(forDraggedPath: item) {
                bookmarks.insert(new, into: group, at: index)
                handled = true
            }
        }
        return handled
    }

    @ViewBuilder private var menu: some View {
        let bookmarks = model.bookmarks
        if bookmark.kind == .file, !isMissing {
            Button { open(bookmark, true) } label: { Label("Open in New Tab", systemImage: "plus.square.on.square") }
            Divider()
        }
        Button { bookmarks.renaming = bookmark } label: {
            Label(isGroup ? "Rename Group…" : "Rename Bookmark…", systemImage: "pencil")
        }
        Menu {
            Button("Top Level") { bookmarks.move(bookmark, into: nil) }
                .disabled(row.parent == nil)
            let groups = bookmarks.groups.filter { $0.bookmark != bookmark && $0.bookmark != row.parent }
            if !groups.isEmpty { Divider() }
            ForEach(groups, id: \.bookmark.key) { group in
                Button(String(repeating: "    ", count: group.depth) + group.bookmark.displayName) {
                    bookmarks.move(bookmark, into: group.bookmark)
                }
            }
        } label: {
            Label("Move to Group", systemImage: "folder")
        }
        Divider()
        Button(role: .destructive) { bookmarks.remove(bookmark) } label: {
            Label(isGroup ? "Remove Group" : "Remove Bookmark", systemImage: "bookmark.slash")
        }
    }
}

/// Asks for a bookmark's new name, and for a new group's name.
struct BookmarkPrompts: ViewModifier {
    @Environment(VaultModel.self) private var model
    @State private var text = ""

    func body(content: Content) -> some View {
        let bookmarks = model.bookmarks
        content
            .alert(bookmarks.renaming?.kind == .group ? "Rename Group" : "Rename Bookmark", isPresented: Binding(
                get: { bookmarks.renaming != nil }, set: { if !$0 { bookmarks.renaming = nil } }
            )) {
                TextField("Name", text: $text)
                Button("Rename") {
                    if let bookmark = bookmarks.renaming { bookmarks.rename(bookmark, to: text) }
                    bookmarks.renaming = nil
                }
                Button("Cancel", role: .cancel) { bookmarks.renaming = nil }
            } message: {
                if bookmarks.renaming?.kind != .group {
                    Text("Leave it empty to show the name of what it points to.")
                }
            }
            .alert("New Bookmark Group", isPresented: Bindable(bookmarks).isCreatingGroup) {
                TextField("Name", text: $text)
                Button("Create") { bookmarks.newGroup(named: text) }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: bookmarks.renaming) { _, bookmark in
                text = bookmark.map { $0.kind == .group ? ($0.title ?? "") : ($0.title ?? $0.displayName) } ?? ""
            }
            .onChange(of: bookmarks.isCreatingGroup) { _, creating in if creating { text = "" } }
    }
}

extension View {
    func bookmarkPrompts() -> some View { modifier(BookmarkPrompts()) }
}

/// Drag a tab onto another to put it there; the strip animates the move.
struct TabReordering: ViewModifier {
    @Environment(VaultModel.self) private var model
    let tab: EditorTab

    func body(content: Content) -> some View {
        content
            .draggable(TabDrag.payload(tab.id)) { Text(tab.title).padding(6) }
            .dropDestination(for: String.self) { items, _ in
                guard let id = items.compactMap(TabDrag.id).first else { return false }
                model.moveTab(id, to: tab.id)
                return true
            }
    }
}
