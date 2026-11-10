import Foundation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import AndesiteCore

/// What the sidebar should show after a bookmark is opened.
enum SidebarShowRequest: Equatable {
    /// The file tree, with the folder selected.
    case files(UUID = UUID())
    /// The search, with the bookmarked query.
    case search(UUID = UUID())
}

extension VaultModel {
    /// Opens what a bookmark points at, as Obsidian does: a note (scrolled
    /// to the heading or block), another file in its app, a folder in the
    /// file tree, a search in the search sidebar, the graph, or a link.
    func openBookmark(_ bookmark: Bookmark, inNewTab: Bool = false) async {
        switch bookmark.kind {
        case .file:
            guard let path = bookmark.path else { return }
            guard let entry = documents.first(where: { $0.path == path }) else {
                if files.contains(where: { $0.path == path }) {
                    openInDefaultApp(path)
                } else {
                    errorMessage = String(localized: "“\(bookmark.displayName)” no longer exists.")
                }
                return
            }
            if let line = await line(of: bookmark, in: entry) {
                open(entry.id, line: line, inNewTab: inNewTab)
            } else {
                open(entry.id, inNewTab: inNewTab)
            }
        case .folder:
            guard let path = bookmark.path else { return }
            var prefix = ""
            for part in path.split(separator: "/") {
                prefix += part + "/"
                sidebar.expandedFolders.insert(prefix)
            }
            selectedFolder = path
            bookmarks.sidebarRequest = .files()
        case .search:
            tagFilter = nil
            sidebar.searchQuery = bookmark.query ?? ""
            bookmarks.sidebarRequest = .search()
        case .graph:
            openGraph()
        case .url:
            guard let string = bookmark.url, let url = URL(string: string), url.scheme != nil else { return }
            #if canImport(AppKit)
            NSWorkspace.shared.open(url)
            #elseif canImport(UIKit)
            await UIApplication.shared.open(url)
            #endif
        case .group, nil:
            break
        }
    }

    /// Bookmarks what a tab shows (the active one by default): its note,
    /// or the vault's graph; or removes that bookmark. Local graphs can't
    /// be bookmarked, as in Obsidian.
    func toggleBookmark(for tab: EditorTab? = nil) {
        guard let tab = tab ?? activeTab else { return }
        if let document = tab.document {
            bookmarks.toggleFile(document.path)
        } else if tab.graph?.mode == .global {
            if let existing = bookmarks.list.all.first(where: { $0.kind == .graph }) {
                bookmarks.remove(existing)
            } else {
                bookmarks.add(.graph())
            }
        }
    }

    /// Whether a tab's note (or graph) is bookmarked.
    func isBookmarked(_ tab: EditorTab? = nil) -> Bool {
        guard let tab = tab ?? activeTab else { return false }
        if let document = tab.document { return bookmarks.bookmark(forFile: document.path) != nil }
        if tab.graph?.mode == .global { return bookmarks.list.all.contains { $0.kind == .graph } }
        return false
    }

    func canBookmark(_ tab: EditorTab? = nil) -> Bool {
        guard let tab = tab ?? activeTab else { return false }
        return tab.document != nil || tab.graph?.mode == .global
    }

    /// A bookmark for a file or folder dragged in from the tree.
    func bookmark(forDraggedPath path: String) -> Bookmark? {
        if documents.contains(where: { $0.path == path }) || files.contains(where: { $0.path == path }) {
            return .file(path)
        }
        let folder = path + "/"
        if files.contains(where: { $0.path.hasPrefix(folder) }) || documents.contains(where: { $0.path.hasPrefix(folder) })
            || emptyFolders.contains(path) {
            return .folder(path)
        }
        return nil
    }

    /// The 1-based line of a heading or block bookmark in the note, from
    /// the text in its editor if it is open, else as saved.
    private func line(of bookmark: Bookmark, in entry: IndexedDocument) async -> Int? {
        guard bookmark.headingTitle != nil || bookmark.blockID != nil else { return nil }
        let text: String
        if let open = document(entry.id) {
            text = open.text
        } else if let vault, let (_, content) = try? await vault.read(entry.path) {
            text = String(decoding: content, as: UTF8.self)
        } else {
            return nil
        }
        if let heading = bookmark.headingTitle {
            let headings = NoteAnalysis(text).headings
            return (headings.first { $0.title == heading }
                    ?? headings.first { $0.title.localizedCaseInsensitiveCompare(heading) == .orderedSame })?.line
        }
        guard let block = bookmark.blockID else { return nil }
        let marker = "^" + block
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasSuffix(" " + marker) || trimmed == marker { return index + 1 }
        }
        return nil
    }
}
