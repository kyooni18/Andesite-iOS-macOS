import Foundation
import AndesiteCore

/// What the inspector shows about the text in the editor (not the last
/// saved or indexed revision): its outline, properties and tags. Made with
/// AndesiteCore's own parsers, the ones the index uses, so the inspector
/// and the index agree on what a heading, a property or a tag is.
nonisolated struct NoteAnalysis: Equatable, Sendable {
    struct Heading: Equatable, Sendable, Identifiable {
        /// 1 to 6.
        let level: Int
        let title: String
        /// 1-based line in the note's text.
        let line: Int
        /// Indentation in the outline: levels skipped below a parent don't indent further.
        var depth = 0
        var id: Int { line }
    }

    struct Tag: Equatable, Sendable, Identifiable {
        /// As written, without "#".
        let name: String
        let canonical: String
        /// In the `tags` property (and so removable), rather than written in the text.
        let isProperty: Bool
        var id: String { canonical }
        /// "project/sub" is under "project".
        var components: [String] { name.split(separator: "/").map(String.init) }
    }

    var headings: [Heading] = []
    var properties: [NoteProperty] = []
    var tags: [Tag] = []
    /// "valid", "absent" or "invalid" (then properties can't be edited).
    var frontmatterState = "absent"
    var diagnostic: String?

    static let empty = NoteAnalysis()

    /// Parses `text`. Cheap enough to run after each pause in typing, but
    /// not on the main actor for long notes.
    init(_ text: String) {
        let bytes = Data(text.utf8)
        guard let metadata = try? ObsidianMetadataParser.parse(bytes) else { return }
        frontmatterState = metadata.state
        diagnostic = metadata.diagnostic
        properties = (try? JSONDecoder().decode([NoteProperty].self, from: Data(metadata.propertiesJSON.utf8))) ?? []
        // A tag in both places is shown once, as the editable property tag.
        var seen = Set<String>()
        tags = metadata.tags
            .sorted { ($0.origin == "frontmatter" ? 0 : 1) < ($1.origin == "frontmatter" ? 0 : 1) }
            .filter { seen.insert($0.canonical).inserted }
            .map { Tag(name: $0.name, canonical: $0.canonical, isProperty: $0.origin == "frontmatter") }
        // The body is parsed alone (as the indexer does), so YAML is never
        // taken for Markdown; its lines are offset back to the note's.
        let facts = (try? MarkdownAnalyzer.analyze(Data(metadata.body.utf8)))?.headings ?? []
        headings = Self.nested(facts.compactMap { heading in
            heading.startLine.map {
                Heading(level: heading.level, title: heading.text.trimmingCharacters(in: .whitespaces),
                        line: $0 + metadata.bodyLineOffset)
            }
        })
    }

    private init() {}

    /// Depth of each heading under the nearest earlier heading of a lower level.
    static func nested(_ headings: [Heading]) -> [Heading] {
        var stack: [Int] = [] // levels of the open ancestors
        return headings.map { heading in
            while let last = stack.last, last >= heading.level { stack.removeLast() }
            var nested = heading
            nested.depth = stack.count
            stack.append(heading.level)
            return nested
        }
    }

    /// The heading whose section holds `line`: the last one at or above it.
    func heading(containing line: Int) -> Heading? {
        headings.last { $0.line <= line }
    }
}
