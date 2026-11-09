import Foundation
import Testing
import simd
import AndesiteCore
@testable import Andesite

@Suite struct NoteAnalysisTests {
    @Test func outlineHasATXAndSetextHeadingsOutsideCodeAndFrontmatter() {
        let text = """
        ---
        title: not a heading
        ---
        # One
        Setext Two
        ----------
        ```md
        # inside a fence
        ```
        #### Four
        ## Three
            # indented code
        #nottag heading
        """
        let headings = NoteAnalysis(text).headings
        #expect(headings.map(\.title) == ["One", "Setext Two", "Four", "Three"])
        #expect(headings.map(\.level) == [1, 2, 4, 2])
        #expect(headings.map(\.line) == [4, 5, 10, 11])
        // Four sits under Two even though level 3 is skipped; Three is Two's sibling.
        #expect(headings.map(\.depth) == [0, 1, 2, 1])
        let analysis = NoteAnalysis(text)
        #expect(analysis.heading(containing: 9)?.title == "Setext Two")
        #expect(analysis.heading(containing: 2) == nil)
    }

    @Test func tagsArePropertyOrInlineOnceEachWithTheirLevels() {
        let analysis = NoteAnalysis("---\ntags: [Project/Sub, both]\nstatus: draft\n---\nText #both and #inline/deep `#code`\n")
        #expect(analysis.tags.map(\.name) == ["Project/Sub", "both", "inline/deep"])
        #expect(analysis.tags.map(\.isProperty) == [true, true, false])
        #expect(analysis.tags[0].components == ["Project", "Sub"])
        #expect(analysis.properties.map(\.name) == ["tags", "status"])
        #expect(analysis.frontmatterState == "valid")
        #expect(NoteAnalysis("---\n: bad: [\n---\n").frontmatterState == "invalid")
    }

    @Test func propertyKindsConvertValuesForTheirControls() {
        #expect(PropertyKind.number.converting(.text(" 42 ")) == .number(42))
        #expect(PropertyKind.list.converting(.text("solo")) == .list(["solo"]))
        #expect(PropertyKind.text.converting(.list([.text("a"), .number(2)])) == .text("a, 2"))
        #expect(PropertyKind.date.converting(.text("2026-11-10T09:30")) == .date("2026-11-10"))
        #expect(PropertyFormat.value(fromText: "x", kind: .number) == nil)
    }
}

@Suite struct GraphModelTests {
    /// a → b → c, d → a, e alone; b and e tagged, c in a folder.
    private func sample() -> GraphData {
        let names = ["a", "b", "c", "d", "e"]
        let ids = names.map { Data($0.utf8) }
        let nodes = names.enumerated().map { offset, name in
            GraphData.Node(id: ids[offset], name: name, path: (name == "c" ? "Deep/Folder/" : "") + name + ".md",
                           folder: name == "c" ? "Deep/Folder" : "", tags: ["b", "e"].contains(name) ? ["work/" + name] : [],
                           kind: .note)
        }
        return GraphData(nodes: nodes, links: [(ids[0], ids[1]), (ids[1], ids[2]), (ids[3], ids[0]), (ids[0], ids[1]), (ids[2], ids[2])])
    }

    @Test func tagsAndUnresolvedLinksAreNodesShownOnRequest() {
        let note = GraphData.Node(id: Data("n".utf8), name: "n", path: "n.md", folder: "", tags: ["전공"], kind: .note)
        let other = GraphData.Node(id: Data("o".utf8), name: "o", path: "o.md", folder: "", tags: ["전공/세부"], kind: .note)
        let tag = GraphData.Node(id: Data("tag:전공".utf8), name: "#전공", path: "전공", folder: "", tags: ["전공"], kind: .tag)
        let ghost = GraphData.Node(id: Data("unresolved:x".utf8), name: "X", path: "X", folder: "", tags: [], kind: .unresolved)
        let data = GraphData(nodes: [note, other, tag, ghost], links: [(note.id, tag.id), (note.id, ghost.id)])
        #expect(GraphFilter().apply(to: data).nodes == [0, 1, 3])  // unresolved links shown, tags not
        #expect(GraphFilter(showTags: true, showUnresolved: false).apply(to: data).nodes == [0, 1, 2])
        // Through a tag, the local graph reaches only when tags are shown.
        #expect(GraphFilter(showTags: true).apply(to: data, center: 0, depth: 1).nodes == [0, 2, 3])
        #expect(GraphSession.matches(other, query: "#전공") && GraphSession.matches(other, query: "tag:세부"))
        #expect(!GraphSession.matches(note, query: "#세부") && GraphSession.matches(ghost, query: "x"))
    }

    @Test func filtersKeepMatchingNotesAndTheEdgesBetweenThem() {
        let data = sample()
        #expect(data.edges.count == 3)  // duplicates and self-links dropped
        #expect(data.folders == ["Deep", "Deep/Folder"])
        #expect(data.tags == ["work", "work/b", "work/e"])
        #expect(GraphFilter().apply(to: data).nodes.count == 5)
        #expect(GraphFilter(showIsolated: false).apply(to: data).nodes == [0, 1, 2, 3])
        let tagged = GraphFilter(tag: "work").apply(to: data)
        #expect(tagged.nodes == [1, 4] && tagged.edges.isEmpty)
        #expect(GraphFilter(folder: "Deep").apply(to: data).nodes == [2])
    }

    @Test func localGraphIsTheNeighbourhoodWithDirections() {
        let data = sample()
        let one = GraphFilter().apply(to: data, center: 0, depth: 1)
        #expect(one.nodes == [0, 1, 3])
        #expect(one.relation[0] == .center && one.relation[1] == .outgoing && one.relation[3] == .incoming)
        let two = GraphFilter().apply(to: data, center: 0, depth: 2)
        #expect(two.nodes == [0, 1, 2, 3] && two.edges.count == 3)
        // Filters apply around the centre, which always stays.
        #expect(GraphFilter(tag: "work").apply(to: data, center: 0, depth: 2).nodes == [0, 1])
    }

    @Test func layoutSettlesWithLinkedNodesCloserThanUnlinkedOnes() {
        // Two triangles, unlinked to each other.
        let edges: [(Int32, Int32)] = [(0, 1), (1, 2), (2, 0), (3, 4), (4, 5), (5, 3)]
        var simulation = ForceSimulation(count: 6, edges: edges, settings: ForceSettings())
        var steps = 0
        while !simulation.isSettled && steps < 2000 { simulation.tick(); steps += 1 }
        #expect(simulation.isSettled)
        let p = simulation.positions
        #expect(p.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        let linked = simd_distance(p[0], p[1]), apart = simd_distance(p[0], p[4])
        #expect(linked < apart)
        // Restarting from the result moves nothing much: positions are reused.
        var again = ForceSimulation(count: 6, edges: edges, initial: p.map { $0 }, settings: ForceSettings(), alpha: 0.3)
        for _ in 0..<50 { again.tick() }
        #expect(zip(p, again.positions).allSatisfy { simd_distance($0, $1) < 15 })
    }

    @MainActor @Test func aChangedGraphKeepsMovingAfterTheLayoutIsReplaced() async throws {
        let session = GraphSession(mode: .global, store: nil)
        session.size = CGSize(width: 400, height: 300)
        session.show(sample())
        session.resume()
        // A change arrives while the first layout is still running.
        try await Task.sleep(for: .milliseconds(50))
        let ids = (sample().nodes.map(\.id) + [Data("f".utf8)])
        let nodes = sample().nodes + [GraphData.Node(id: ids[5], name: "f", path: "f.md", folder: "", tags: [], kind: .note)]
        session.show(GraphData(nodes: nodes, links: [(ids[0], ids[1]), (ids[5], ids[0])]))
        let start = session.positions
        #expect(start.count == 6)
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.positions.count == 6)
        #expect(zip(start, session.positions).contains { simd_distance($0, $1) > 1 }, "the new layout never ran")
        session.stop()
    }

    @Test func viewportZoomKeepsTheAnchorAndFitShowsEverything() {
        var viewport = GraphViewport()
        let size = CGSize(width: 400, height: 300)
        let anchor = CGPoint(x: 100, y: 80)
        let before = viewport.world(anchor, in: size)
        viewport.zoom(by: 2.5, around: anchor, in: size)
        #expect(simd_distance(viewport.world(anchor, in: size), before) < 1e-3)
        let points: [SIMD2<Float>] = [[-500, -20], [300, 200]]
        let fit = GraphViewport.fitting(points, in: size)
        for point in points {
            let screen = fit.screen(point, in: size)
            #expect(screen.x >= 0 && screen.x <= size.width && screen.y >= 0 && screen.y <= size.height)
        }
    }
}
