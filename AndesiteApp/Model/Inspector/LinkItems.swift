import Foundation
import AndesiteCore

/// One note that links to the inspected document, with each place it does.
struct BacklinkGroup: Equatable, Identifiable {
    struct Mention: Equatable, Identifiable {
        /// 1-based line in the linking note, when known.
        let line: Int?
        let excerpt: String
        let id: Int
    }

    let sourceID: Data
    let path: String
    let mentions: [Mention]
    var id: Data { sourceID }
    var name: String { NoteName.of(path) }
    var folder: String? { NoteName.folder(of: path) }

    /// Groups mentions by linking note, in path order, mentions in line order.
    static func grouped(_ mentions: [VaultLinkMention]) -> [BacklinkGroup] {
        Dictionary(grouping: mentions, by: \.sourceID).map { id, items in
            let sorted = items.sorted { ($0.line ?? 0) < ($1.line ?? 0) }
            return BacklinkGroup(sourceID: id, path: items[0].sourcePath, mentions: sorted.enumerated().map { index, item in
                Mention(line: item.line, excerpt: item.excerpt ?? item.display ?? item.target, id: index)
            })
        }
        .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}

/// A distinct place the inspected document links to.
struct OutgoingLink: Equatable, Identifiable {
    enum Status: Equatable {
        case resolved(id: Data, path: String)
        /// No such note yet; following the link creates it.
        case missing
        /// Several notes match equally well.
        case ambiguous
        /// A URL.
        case external
    }

    /// The link's target as written.
    let target: String
    let status: Status
    /// How many links in the note go here.
    let count: Int
    let isEmbed: Bool

    var id: String {
        switch status {
        case .resolved(let id, _): "id:" + id.base64EncodedString()
        default: "target:" + target.lowercased()
        }
    }

    var title: String {
        switch status {
        case .resolved(_, let path): NoteName.of(path)
        default: target
        }
    }

    /// One item per resolved document, or per unresolved target, in first-use
    /// order. Links within the note itself (`[[#Heading]]`) are left out.
    static func items(_ mentions: [VaultLinkMention], from sourceID: Data) -> [OutgoingLink] {
        var order: [String] = []
        var items: [String: OutgoingLink] = [:]
        for mention in mentions where !(mention.target.isEmpty || mention.documentID == sourceID) {
            let status: Status
            switch mention.status {
            case "resolved":
                guard let id = mention.documentID, let path = mention.documentPath else { continue }
                status = .resolved(id: id, path: path)
            case "missing": status = .missing
            case "ambiguous": status = .ambiguous
            case "external": status = .external
            default: continue
            }
            let item = OutgoingLink(target: mention.target, status: status, count: 1, isEmbed: mention.embed)
            if let existing = items[item.id] {
                items[item.id] = OutgoingLink(target: existing.target, status: existing.status,
                                              count: existing.count + 1, isEmbed: existing.isEmbed && item.isEmbed)
            } else {
                order.append(item.id)
                items[item.id] = item
            }
        }
        return order.compactMap { items[$0] }
    }
}

/// How notes are named in the app: the file name without ".md".
enum NoteName {
    static func of(_ path: String) -> String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    static func folder(of path: String) -> String? {
        let parts = path.split(separator: "/")
        return parts.count > 1 ? parts.dropLast().joined(separator: "/") : nil
    }
}
