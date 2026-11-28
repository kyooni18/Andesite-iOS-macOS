import Foundation
import Observation
import AndesiteCore

/// The open vault's bookmarks, as Obsidian keeps them (`bookmarks.json` in
/// `.obsidian`, or in `.andesite` for a vault Obsidian hasn't opened): notes,
/// headings and blocks in notes, folders, searches, the graph and links, in
/// groups. The backend reads and writes the file and moves bookmarks along
/// with renamed files; this keeps the list the views show.
@MainActor @Observable
final class BookmarksModel {
    private(set) var list = BookmarkList()
    /// Groups shown open in the Bookmarks list (by `Bookmark.key`).
    var expandedGroups: Set<String> = []
    /// Set when an opened bookmark should bring the file tree or the
    /// search forward in the sidebar.
    var sidebarRequest: SidebarShowRequest?
    /// The bookmark whose name is being edited (an alert asks for it).
    var renaming: Bookmark?
    /// Asking for a new group's name.
    var isCreatingGroup = false

    @ObservationIgnored private var vault: Vault?
    @ObservationIgnored var onError: (String) -> Void = { _ in }

    func attach(_ vault: Vault?) {
        self.vault = vault
        list = BookmarkList()
        expandedGroups = []
    }

    /// Reads the file again (Obsidian, sync or a rename may have changed it).
    @discardableResult
    func reload() async -> Bool {
        guard let vault else { return false }
        guard let loaded = try? await vault.bookmarks(), vault === self.vault, loaded != list else { return false }
        list = loaded
        return true
    }

    // MARK: Queries

    var isEmpty: Bool { list.items.isEmpty }

    func bookmark(forFile path: String, subpath: String? = nil) -> Bookmark? {
        list.bookmark(forFile: path, subpath: subpath)
    }

    func bookmark(forFolder path: String) -> Bookmark? { list.bookmark(forFolder: path) }

    /// Every group, with its nesting depth, for "Move to Group" menus.
    var groups: [(bookmark: Bookmark, depth: Int)] {
        func walk(_ items: [Bookmark], _ depth: Int) -> [(Bookmark, Int)] {
            items.filter { $0.kind == .group }.flatMap { [($0, depth)] + walk($0.items ?? [], depth + 1) }
        }
        return walk(list.items, 0)
    }

    // MARK: Changes

    /// Bookmarks the file (or the heading or block `subpath` in it), or
    /// removes its bookmark if it has one.
    func toggleFile(_ path: String, subpath: String? = nil) {
        if let existing = bookmark(forFile: path, subpath: subpath) {
            remove(existing)
        } else {
            add(.file(path, subpath: subpath))
        }
    }

    func toggleFolder(_ path: String) {
        if let existing = bookmark(forFolder: path) { remove(existing) } else { add(.folder(path)) }
    }

    func add(_ bookmark: Bookmark, to group: Bookmark? = nil) {
        change(String(localized: "The bookmark couldn’t be added.")) { try $0.add(bookmark, to: group) }
    }

    /// Removes a bookmark, or a group with everything in it.
    func remove(_ bookmark: Bookmark) {
        change(String(localized: "The bookmark couldn’t be removed.")) { try $0.remove(bookmark) }
    }

    /// Sets the name shown for a bookmark (empty: its target's name).
    func rename(_ bookmark: Bookmark, to title: String) {
        var renamed = bookmark
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // Unchanged from the name it already shows: no title of its own.
        if bookmark.title == nil, title == bookmark.displayName { return }
        renamed.title = title.isEmpty && bookmark.kind != .group ? nil : title
        guard renamed != bookmark else { return }
        let replacement = renamed
        change(String(localized: "The bookmark couldn’t be renamed.")) { try $0.replace(bookmark, with: replacement) }
    }

    func newGroup(named title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let group = Bookmark.group(title)
        expandedGroups.insert(group.key)
        add(group)
    }

    /// Moves a bookmark into `group` (nil: the top level), before the
    /// bookmark at `index` there (nil: at the end).
    func move(_ bookmark: Bookmark, into group: Bookmark?, at index: Int? = nil) {
        guard bookmark != group else { return }
        if let group { expandedGroups.insert(group.key) }
        change(String(localized: "The bookmark couldn’t be moved.")) { try $0.move(bookmark, into: group, at: index) }
    }

    /// Adds a bookmark into `group` (nil: the top level) before the
    /// bookmark at `index` there (nil: at the end).
    func insert(_ bookmark: Bookmark, into group: Bookmark?, at index: Int?) {
        change(String(localized: "The bookmark couldn’t be added.")) {
            try $0.add(bookmark, to: group)
            try $0.move(bookmark, into: group, at: index)
        }
    }

    /// Applies `edit` to the list on screen at once, then to the file.
    private func change(_ failure: String, _ edit: @escaping @Sendable (inout BookmarkList) throws -> Void) {
        guard let vault else { return }
        var local = list
        guard (try? edit(&local)) != nil else { return }
        list = local
        Task {
            do {
                let saved = try await vault.updateBookmarks(edit)
                if vault === self.vault { list = saved }
            } catch {
                onError(failure + " " + VaultModel.describe(error))
                await reload()
            }
        }
    }
}

extension Bookmark {
    /// Stable while the list is shown: a bookmark's identity in views and
    /// for dragging (Obsidian's items carry no ID; their creation time
    /// with what they point at tells them apart).
    var key: String {
        [type, String(ctime), path ?? "", subpath ?? "", query ?? "", url ?? "", kind == .group ? title ?? "" : ""]
            .joined(separator: "\u{1F}")
    }

    /// The SF Symbol for its kind, as Obsidian's icons.
    var systemImage: String {
        switch kind {
        case .file:
            guard let subpath, !subpath.isEmpty else {
                return (path ?? "").lowercased().hasSuffix(".md") ? "doc.text" : "doc"
            }
            return subpath.hasPrefix("#^") ? "square.dashed" : "number"
        case .folder: return "folder"
        case .search: return "magnifyingglass"
        case .graph: return "point.3.connected.trianglepath.dotted"
        case .url: return "link"
        case .group: return "folder"
        case nil: return "bookmark"
        }
    }

    /// A heading's text, from `#Heading` (the last part of `#A#B`).
    var headingTitle: String? {
        guard kind == .file, let subpath, subpath.hasPrefix("#"), !subpath.hasPrefix("#^") else { return nil }
        return subpath.split(separator: "#").last.map(String.init)
    }

    /// A block's ID, from `#^block-id`.
    var blockID: String? {
        guard kind == .file, let subpath, subpath.hasPrefix("#^") else { return nil }
        return String(subpath.dropFirst(2))
    }
}
