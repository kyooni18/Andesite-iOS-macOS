import SwiftUI

/// Notes that link to the active one, each with the lines that do.
/// Clicking a line opens that note scrolled to it.
struct BacklinksSection: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector

    var body: some View {
        let groups = inspector.backlinks
        InspectorSection("Backlinks", id: "backlinks", count: inspector.linksLoaded ? groups.count : nil) {
            if groups.isEmpty {
                InspectorPlaceholder(inspector.linksLoaded ? "No backlinks" : "Loading…")
            } else {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            InspectorRow {
                                model.open(group.sourceID, inNewTab: NSEvent.modifierFlags.contains(.command))
                            } label: {
                                NoteLabel(name: group.name, folder: group.folder)
                            }
                            .help(group.path)
                            ForEach(group.mentions) { mention in
                                InspectorRow {
                                    let inNewTab = NSEvent.modifierFlags.contains(.command)
                                    if let line = mention.line {
                                        model.open(group.sourceID, line: line, inNewTab: inNewTab)
                                    } else {
                                        model.open(group.sourceID, inNewTab: inNewTab)
                                    }
                                } label: {
                                    Text(mention.excerpt)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                        .padding(.leading, 18)
                                }
                                .help(mention.line.map { "Line \($0)" } ?? "")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The distinct notes (and other targets) the active note links to.
struct OutgoingLinksSection: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    let document: OpenDocument

    var body: some View {
        let links = inspector.outgoing
        InspectorSection("Outgoing Links", id: "outgoing", count: inspector.linksLoaded ? links.count : nil) {
            if links.isEmpty {
                InspectorPlaceholder(inspector.linksLoaded ? "No outgoing links" : "Loading…")
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(links) { link in
                        InspectorRow { follow(link) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: icon(link))
                                    .font(.system(size: 11))
                                    .foregroundStyle(isUnresolved(link) ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                                    .frame(width: 14)
                                Text(link.title)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(isUnresolved(link) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                                    .lineLimit(1)
                                    .italic(link.status == .missing)
                                Spacer(minLength: 0)
                                if link.count > 1 {
                                    Text("\(link.count)")
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .help(help(link))
                        .disabled(link.status == .ambiguous)
                    }
                }
            }
        }
    }

    private func follow(_ link: OutgoingLink) {
        let inNewTab = NSEvent.modifierFlags.contains(.command)
        switch link.status {
        case .resolved(let id, _):
            model.open(id, inNewTab: inNewTab)
        case .missing:
            // Like clicking the link in the editor: creates the note.
            Task { await model.openWikiLink(link.target, inNewTab: inNewTab) }
        case .external:
            if let url = URL(string: link.target) { NSWorkspace.shared.open(url) }
        case .ambiguous:
            break
        }
    }

    private func isUnresolved(_ link: OutgoingLink) -> Bool {
        link.status == .missing || link.status == .ambiguous
    }

    private func icon(_ link: OutgoingLink) -> String {
        switch link.status {
        case .resolved(_, let path): path.lowercased().hasSuffix(".md") ? "doc.text" : "paperclip"
        case .missing: "doc.badge.plus"
        case .ambiguous: "exclamationmark.triangle"
        case .external: "globe"
        }
    }

    private func help(_ link: OutgoingLink) -> String {
        switch link.status {
        case .resolved(_, let path): path
        case .missing: "“\(link.target)” doesn’t exist yet. Click to create it."
        case .ambiguous: "“\(link.target)” matches several notes. Write more of its path to choose one."
        case .external: link.target
        }
    }
}

/// A note's name with its folder after it.
struct NoteLabel: View {
    let name: String
    let folder: String?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(name)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
            if let folder {
                Text(folder)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
    }
}
