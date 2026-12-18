import Foundation
import AndesiteCore

/// A folder, note or other file in the sidebar tree, built from paths.
struct DocumentNode: Identifiable, Hashable {
    /// The vault-relative path; folders end with "/" so they never collide with documents.
    let id: String
    let name: String
    /// Set for notes, which open in the editor.
    let documentID: Data?
    /// nil for files, so the tree shows no disclosure triangle for them.
    var children: [DocumentNode]?
    var created: Date = .distantPast
    var modified: Date = .distantPast

    var isFolder: Bool { children != nil }
    /// A file that isn't a note; it opens in its own app.
    var isOtherFile: Bool { !isFolder && documentID == nil }
}

struct FileDates: Equatable, Sendable {
    var created: Date
    var modified: Date
}

enum DocumentTree {
    /// Folders (on top unless `options` says otherwise) and files, ordered
    /// by `options`. Names sort the way Finder does; a folder's dates are
    /// its newest and oldest contents'.
    static func build(_ documents: [IndexedDocument], files: [VaultFile] = [], emptyFolders: Set<String> = [],
                      diskDates: [String: FileDates] = [:],
                      options: TreeOptions = TreeOptions()) -> [DocumentNode] {
        let folder = Folder()
        func folderFor(_ path: String) -> Folder {
            var current = folder, prefix = ""
            for part in path.split(separator: "/").dropLast().map(String.init) {
                prefix += part + "/"
                current = current.subfolder(part, path: prefix)
            }
            return current
        }
        for path in emptyFolders { _ = folderFor(path + "/x") }
        let dates = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        for document in documents {
            let file = dates[document.path]
            folderFor(document.path).files.append(DocumentNode(
                id: document.path, name: document.displayTitle, documentID: document.id, children: nil,
                created: diskDates[document.path]?.created ?? file?.created ?? .distantPast,
                modified: diskDates[document.path]?.modified ?? file?.modified ?? .distantPast))
        }
        if options.showsOtherFiles {
            for file in files where file.kind != "markdown" {
                let name = file.path.split(separator: "/").last.map(String.init) ?? file.path
                folderFor(file.path).files.append(DocumentNode(id: file.path, name: name, documentID: nil, children: nil,
                                                               created: diskDates[file.path]?.created ?? file.created,
                                                               modified: diskDates[file.path]?.modified ?? file.modified))
            }
        }
        return folder.nodes(options)
    }

    private final class Folder {
        var subfolders: [String: (path: String, folder: Folder)] = [:]
        var files: [DocumentNode] = []

        func subfolder(_ name: String, path: String) -> Folder {
            if let existing = subfolders[name] { return existing.folder }
            let created = Folder()
            subfolders[name] = (path, created)
            return created
        }

        func nodes(_ options: TreeOptions) -> [DocumentNode] {
            let folders = subfolders.map { name, entry in
                let children = entry.folder.nodes(options)
                return DocumentNode(id: entry.path, name: name, documentID: nil, children: children,
                                    created: children.map(\.created).min() ?? .distantPast,
                                    modified: children.map(\.modified).max() ?? .distantPast)
            }
            let sortedFolders = folders.sorted { DocumentTree.precedes($0, $1, options) }
            let sortedFiles = files.sorted { DocumentTree.precedes($0, $1, options) }
            return options.foldersFirst ? sortedFolders + sortedFiles
                                        : (sortedFolders + sortedFiles).sorted { DocumentTree.precedes($0, $1, options) }
        }
    }

    static func precedes(_ a: DocumentNode, _ b: DocumentNode, _ options: TreeOptions) -> Bool {
        let byName = a.name.localizedStandardCompare(b.name)
        switch options.sort {
        case .name:
            return options.reversed ? byName == .orderedDescending : byName == .orderedAscending
        case .created, .modified:
            let (x, y) = options.sort == .created ? (a.created, b.created) : (a.modified, b.modified)
            // Newest first unless reversed; ties by name.
            if x != y { return options.reversed ? x < y : x > y }
            return byName == .orderedAscending
        }
    }
}

/// One visible row of the tree with what it needs to draw its depth guides.
struct DocumentTreeRowInfo: Identifiable {
    let node: DocumentNode
    /// 0 at the vault root.
    let depth: Int
    /// For each ancestor column (all but the row's own), whether a guide
    /// line passes through because that ancestor has later siblings.
    let continues: [Bool]
    /// The last child of its folder: its guide ends in a curve.
    let isLast: Bool
    var id: String { node.id }
}

extension DocumentTree {
    /// The rows shown for `nodes` with the folders in `expanded` open.
    static func visibleRows(_ nodes: [DocumentNode], expanded: Set<String>) -> [DocumentTreeRowInfo] {
        var rows: [DocumentTreeRowInfo] = []
        func visit(_ nodes: [DocumentNode], depth: Int, continues: [Bool]) {
            for (index, node) in nodes.enumerated() {
                let isLast = index == nodes.count - 1
                rows.append(DocumentTreeRowInfo(node: node, depth: depth, continues: continues, isLast: isLast))
                if let children = node.children, expanded.contains(node.id) {
                    visit(children, depth: depth + 1, continues: depth == 0 ? [] : continues + [!isLast])
                }
            }
        }
        visit(nodes, depth: 0, continues: [])
        return rows
    }
}
