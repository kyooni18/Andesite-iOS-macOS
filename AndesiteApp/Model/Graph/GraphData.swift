import Foundation
import AndesiteCore

/// The vault's graph as flat arrays, for filtering, layout and drawing:
/// nodes by index, edges as pairs of node indices. Built once per
/// `VaultGraph` snapshot; everything after works on indices.
nonisolated struct GraphData: Sendable {
    struct Node: Sendable, Equatable {
        enum Kind: Sendable, Equatable {
            case note, attachment
            /// A tag, linked from every note that has it.
            case tag
            /// A link target that is no file yet (or matches several).
            case unresolved
        }

        let id: Data
        /// What's drawn: a file's name, "#tag", or a link's target.
        let name: String
        /// A file's path; a tag's canonical name; an unresolved link's target.
        let path: String
        let folder: String
        /// Canonical tags (a tag node's own tag).
        let tags: [String]
        let kind: Kind

        var isAttachment: Bool { kind == .attachment }
        /// A tag or an unresolved link: a node with no file of its own.
        var isVirtual: Bool { kind == .tag || kind == .unresolved }
    }

    struct Edge: Sendable, Equatable, Hashable {
        let source: Int32
        let target: Int32
    }

    let nodes: [Node]
    /// Directed, one per linked pair and direction.
    let edges: [Edge]
    let index: [Data: Int]
    /// Number of edges touching each node, either direction.
    let degree: [Int]
    /// Linked nodes of each node, outgoing and incoming.
    let outgoing: [[Int32]]
    let incoming: [[Int32]]

    /// The files and resolved links of `graph`, plus a node per tag (linked
    /// from its notes) and per unresolved link target (linked from the notes
    /// that point at it), which views show or hide.
    init(_ graph: VaultGraph) {
        var nodes = graph.nodes.map {
            Node(id: $0.id, name: $0.name, path: $0.path, folder: $0.folder, tags: $0.tags,
                 kind: $0.kind == "markdown" ? .note : .attachment)
        }
        var links = graph.edges.map { ($0.source, $0.target) }
        var virtual = Set<Data>()
        for node in graph.nodes where node.kind == "markdown" {
            for tag in node.tags {
                let id = Data(("tag:" + tag).utf8)
                if virtual.insert(id).inserted {
                    nodes.append(Node(id: id, name: "#" + tag, path: tag, folder: "", tags: [tag], kind: .tag))
                }
                links.append((node.id, id))
            }
        }
        for link in graph.unresolved {
            // One node per target, however it is cased.
            var key = link.target.precomposedStringWithCanonicalMapping.lowercased()
            if key.hasSuffix(".md") { key.removeLast(3) }
            let id = Data(("unresolved:" + key).utf8)
            if virtual.insert(id).inserted {
                nodes.append(Node(id: id, name: link.target, path: link.target, folder: "", tags: [], kind: .unresolved))
            }
            links.append((link.source, id))
        }
        self.init(nodes: nodes, links: links)
    }

    /// `links` are (source, target) node IDs; ones to unknown nodes are dropped.
    init(nodes: [Node], links: [(Data, Data)]) {
        var index: [Data: Int] = [:]
        index.reserveCapacity(nodes.count)
        for (offset, node) in nodes.enumerated() { index[node.id] = offset }
        var outgoing = Array(repeating: [Int32](), count: nodes.count)
        var incoming = Array(repeating: [Int32](), count: nodes.count)
        var edges: [Edge] = []
        edges.reserveCapacity(links.count)
        var seen = Set<Edge>()
        for (sourceID, targetID) in links {
            guard let source = index[sourceID], let target = index[targetID], source != target else { continue }
            let edge = Edge(source: Int32(source), target: Int32(target))
            guard seen.insert(edge).inserted else { continue }
            edges.append(edge)
            outgoing[source].append(Int32(target))
            incoming[target].append(Int32(source))
        }
        self.nodes = nodes
        self.edges = edges
        self.index = index
        self.outgoing = outgoing
        self.incoming = incoming
        degree = zip(outgoing, incoming).map { $0.count + $1.count }
    }

    /// Every folder that holds a file (and their parents), sorted.
    var folders: [String] {
        var result = Set<String>()
        for node in nodes where !node.isVirtual && !node.folder.isEmpty {
            var parts = node.folder.split(separator: "/").map(String.init)
            while !parts.isEmpty {
                result.insert(parts.joined(separator: "/"))
                parts.removeLast()
            }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Every tag on a note (and the parents of nested tags), sorted.
    var tags: [String] {
        var result = Set<String>()
        for node in nodes where node.kind == .note {
            for tag in node.tags {
                var parts = tag.split(separator: "/").map(String.init)
                while !parts.isEmpty {
                    result.insert(parts.joined(separator: "/"))
                    parts.removeLast()
                }
            }
        }
        return result.sorted()
    }
}

/// Which of the vault's nodes and edges a graph view shows.
nonisolated struct GraphFilter: Equatable, Sendable {
    /// Only notes with this tag or a tag nested under it (canonical).
    var tag: String?
    /// Only notes in this folder or below it.
    var folder: String?
    /// Notes with no links in what is shown.
    var showIsolated = true
    var showAttachments = false
    /// Tags as nodes, linked to their notes.
    var showTags = false
    /// Links to notes that don't exist (yet), as nodes.
    var showUnresolved = true

    /// Whether a node passes the filter on its own (before links count).
    func admits(_ node: GraphData.Node) -> Bool {
        switch node.kind {
        case .attachment: guard showAttachments else { return false }
        case .tag: return showTags && (tag.map { matches(node.tags, $0) } ?? true)
        case .unresolved: return showUnresolved
        case .note: break
        }
        if let folder, !(node.folder == folder || node.folder.hasPrefix(folder + "/")) { return false }
        if let tag, !matches(node.tags, tag) { return false }
        return true
    }

    private func matches(_ tags: [String], _ wanted: String) -> Bool {
        tags.contains { $0 == wanted || $0.hasPrefix(wanted + "/") }
    }

    /// The subset of `data` that passes the filter. With `center`, only the
    /// nodes within `depth` links of it (through nodes that pass), which
    /// always include the centre itself. Tags and unresolved links are
    /// shown only where they connect to a file that is shown.
    func apply(to data: GraphData, center: Int? = nil, depth: Int = 1) -> GraphSubset {
        var included = data.nodes.enumerated().map { $0.offset == center || admits($0.element) }
        if let center {
            let distance = Self.neighbourhood(of: center, depth: depth, in: data) { included[$0] }
            for offset in included.indices where distance[offset] == nil { included[offset] = false }
        }
        var linkedToFile = [Bool](repeating: false, count: data.nodes.count)
        for edge in data.edges where included[Int(edge.source)] && included[Int(edge.target)] {
            let source = Int(edge.source), target = Int(edge.target)
            if !data.nodes[source].isVirtual { linkedToFile[target] = true }
            if !data.nodes[target].isVirtual { linkedToFile[source] = true }
        }
        var nodes: [Int32] = []
        for offset in data.nodes.indices where included[offset] {
            let keep = offset == center || linkedToFile[offset] || (showIsolated && !data.nodes[offset].isVirtual)
            if keep { nodes.append(Int32(offset)) } else { included[offset] = false }
        }
        let edges = data.edges.filter { included[Int($0.source)] && included[Int($0.target)] }
        var relation: [Int32: GraphSubset.Relation] = [:]
        if let center {
            relation[Int32(center)] = .center
            for target in data.outgoing[center] where included[Int(target)] { relation[target] = .outgoing }
            for source in data.incoming[center] where included[Int(source)] {
                relation[source] = relation[source] == .outgoing ? .both : .incoming
            }
        }
        return GraphSubset(nodes: nodes, edges: edges, center: center.map(Int32.init), relation: relation)
    }

    /// Distance in links from `center` of every node within `depth`,
    /// travelling only through nodes `passable` allows.
    static func neighbourhood(of center: Int, depth: Int, in data: GraphData,
                              passable: (Int) -> Bool = { _ in true }) -> [Int: Int] {
        var distance = [center: 0]
        var frontier = [center]
        for step in 1...max(depth, 1) {
            var next: [Int] = []
            for node in frontier {
                for neighbour in data.outgoing[node] + data.incoming[node]
                where distance[Int(neighbour)] == nil && passable(Int(neighbour)) {
                    distance[Int(neighbour)] = step
                    next.append(Int(neighbour))
                }
            }
            frontier = next
        }
        return distance
    }
}

/// The nodes and edges a graph view shows, as indices into `GraphData`.
nonisolated struct GraphSubset: Sendable, Equatable {
    /// How a node relates to the centre of a local graph.
    enum Relation: Sendable, Equatable {
        case center
        /// The centre links to it.
        case outgoing
        /// It links to the centre.
        case incoming
        case both
    }

    let nodes: [Int32]
    let edges: [GraphData.Edge]
    let center: Int32?
    /// Only for the centre and the nodes linked to it directly.
    let relation: [Int32: Relation]

    static let empty = GraphSubset(nodes: [], edges: [], center: nil, relation: [:])
}
