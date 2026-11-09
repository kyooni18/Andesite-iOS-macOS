import Foundation
import AndesiteCore

/// A folder or document in the sidebar tree, built from document paths.
struct DocumentNode: Identifiable, Hashable {
    /// The vault-relative path; folders end with "/" so they never collide with documents.
    let id: String
    let name: String
    let documentID: Data?
    /// nil for documents, so the tree shows no disclosure triangle for them.
    var children: [DocumentNode]?

    var isFolder: Bool { documentID == nil }
}

enum DocumentTree {
    /// Folders first, then documents, each sorted by name the way Finder does.
    static func build(_ documents: [IndexedDocument], emptyFolders: Set<String> = []) -> [DocumentNode] {
        let folder = Folder()
        for path in emptyFolders {
            var current = folder
            var prefix = ""
            for part in path.split(separator: "/").map(String.init) {
                prefix += part + "/"
                current = current.subfolder(part, path: prefix)
            }
        }
        for document in documents {
            let parts = document.path.split(separator: "/").map(String.init)
            var current = folder
            var prefix = ""
            for part in parts.dropLast() {
                prefix += part + "/"
                current = current.subfolder(part, path: prefix)
            }
            current.documents.append(DocumentNode(id: document.path, name: document.displayTitle,
                                                  documentID: document.id, children: nil))
        }
        return folder.nodes()
    }

    private final class Folder {
        var subfolders: [String: (path: String, folder: Folder)] = [:]
        var documents: [DocumentNode] = []

        func subfolder(_ name: String, path: String) -> Folder {
            if let existing = subfolders[name] { return existing.folder }
            let created = Folder()
            subfolders[name] = (path, created)
            return created
        }

        func nodes() -> [DocumentNode] {
            let folders = subfolders
                .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map { DocumentNode(id: $0.value.path, name: $0.key, documentID: nil, children: $0.value.folder.nodes()) }
            let files = documents.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return folders + files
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
