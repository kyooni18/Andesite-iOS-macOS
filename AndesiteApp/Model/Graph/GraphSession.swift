import Foundation
import CoreGraphics
import Observation
import simd

/// One graph view: which part of the graph it shows (all of it, or one
/// note's neighbourhood, then filters), its running layout, its viewport,
/// and what the pointer is over. Platform-neutral: a view draws
/// `positions` and forwards pointer events here.
@MainActor @Observable
final class GraphSession {
    let mode: GraphTab.Mode

    var filter = GraphFilter() { didSet { if filter != oldValue { rebuild() } } }
    /// How many links out from the centre a local graph reaches.
    var depth = 1 { didSet { if depth != oldValue { rebuild() } } }
    var settings = ForceSettings() {
        didSet {
            guard settings != oldValue, let engine else { return }
            Task { await engine.update(settings); resume() }
        }
    }
    /// Multiplies every node's size.
    var nodeScale: Float = 1
    /// Nodes matching this are highlighted: by name or path, or with
    /// "#tag" (or "tag:tag") the notes with that tag, nested tags included.
    var searchText = "" { didSet { if searchText != oldValue { updateMatches() } } }
    var viewport = GraphViewport()
    /// The view's size, for fitting and hit-testing.
    var size: CGSize = .zero

    private(set) var data: GraphData?
    private(set) var subset = GraphSubset.empty
    /// One per `subset.nodes`, in layout coordinates.
    private(set) var positions: [SIMD2<Float>] = []
    /// Local indices (into `subset.nodes`).
    private(set) var hovered: Int?
    private(set) var highlighted: Set<Int> = []
    private(set) var matches: Set<Int> = []
    /// The centre of a local graph isn't in the graph (not indexed yet, or deleted).
    private(set) var isCenterMissing = false

    @ObservationIgnored private weak var store: GraphStore?
    @ObservationIgnored private var engine: GraphLayoutEngine?
    @ObservationIgnored private var running: Task<Void, Never>?
    /// Counts layouts, so frames from one that was replaced are dropped.
    @ObservationIgnored private var layoutGeneration = 0
    @ObservationIgnored private var dragging: Int?
    @ObservationIgnored private var hitIndex: (frame: Int, cell: Float, index: GraphHitIndex)?
    @ObservationIgnored private var frame = 0
    @ObservationIgnored private var hasFitted = false
    @ObservationIgnored private var isActive = false
    /// The subset's neighbours, by local index.
    @ObservationIgnored private var neighbours: [[Int]] = []

    init(mode: GraphTab.Mode, store: GraphStore?) {
        self.mode = mode
        self.store = store
    }

    var nodeCount: Int { subset.nodes.count }
    var edgeCount: Int { subset.edges.count }

    func node(_ local: Int) -> GraphData.Node? {
        guard let data, subset.nodes.indices.contains(local) else { return nil }
        return data.nodes[Int(subset.nodes[local])]
    }

    func relation(_ local: Int) -> GraphSubset.Relation? { subset.relation[subset.nodes[local]] }

    /// A node's radius in layout units: bigger for more links.
    func radius(_ local: Int) -> Float {
        guard let data else { return 4 }
        return (3.5 + sqrtf(Float(data.degree[Int(subset.nodes[local])])) * 1.4) * nodeScale
    }

    // MARK: Data

    /// Shows a (new) snapshot, keeping the layout of nodes already shown.
    func show(_ data: GraphData) {
        self.data = data
        rebuild()
    }

    /// Recomputes what's shown and restarts the layout from the current
    /// positions: only new nodes need placing, so small changes barely move.
    private func rebuild() {
        guard let data else { return }
        var center: Int?
        if case .local(let id) = mode {
            center = data.index[id]
            isCenterMissing = center == nil
            guard center != nil else {
                replaceLayout(with: .empty, previous: [:])
                return
            }
        }
        var previous: [Data: SIMD2<Float>] = mode == .global ? (store?.savedPositions ?? [:]) : [:]
        if let old = self.data {
            for (local, global) in subset.nodes.enumerated() where Int(global) < old.nodes.count && local < positions.count {
                previous[old.nodes[Int(global)].id] = positions[local]
            }
        }
        let next = filter.apply(to: data, center: center, depth: depth)
        guard next != subset || positions.count != next.nodes.count else { return }
        replaceLayout(with: next, previous: previous)
    }

    private func replaceLayout(with next: GraphSubset, previous: [Data: SIMD2<Float>]) {
        guard let data else { return }
        // The old layout stops here, so the new one can start at once.
        running?.cancel()
        running = nil
        layoutGeneration += 1
        let generation = layoutGeneration
        subset = next
        var local: [Int32: Int32] = [:]
        for (offset, global) in next.nodes.enumerated() { local[global] = Int32(offset) }
        let edges = next.edges.compactMap { edge -> (Int32, Int32)? in
            guard let s = local[edge.source], let t = local[edge.target] else { return nil }
            return (s, t)
        }
        neighbours = Array(repeating: [], count: next.nodes.count)
        for (s, t) in edges {
            neighbours[Int(s)].append(Int(t))
            neighbours[Int(t)].append(Int(s))
        }
        let initial = next.nodes.map { previous[data.nodes[Int($0)].id] }
        let known = initial.compactMap { $0 }.count
        // A few new nodes only nudge the layout; a new layout animates in full.
        let alpha: Float = known == 0 ? 1 : (Float(next.nodes.count - known) / Float(max(next.nodes.count, 1)) < 0.2 ? 0.3 : 0.8)
        let simulation = ForceSimulation(count: next.nodes.count, edges: edges, initial: initial, settings: settings, alpha: alpha)
        positions = simulation.positions
        frame += 1
        hovered = nil
        highlighted = []
        updateMatches()
        if known == 0 { hasFitted = false }
        engine = GraphLayoutEngine(simulation) { [weak self] frame in
            guard let self, self.layoutGeneration == generation else { return }
            self.receive(frame)
        }
        if isActive { resume() }
    }

    private func receive(_ frame: [SIMD2<Float>]) {
        guard frame.count == positions.count else { return }
        positions = frame
        self.frame += 1
        if !hasFitted, size.width > 0 {
            hasFitted = true
            zoomToFit()
        }
    }

    // MARK: Running

    /// Starts (or continues) the layout while the view is on screen.
    func resume() {
        isActive = true
        guard let engine, running == nil else { return }
        let task = Task { await engine.run() }
        running = task
        Task { [weak self] in
            await task.value
            guard let self, self.running == task else { return }
            self.running = nil
            // Reheated (a drag, new settings) just as it settled: keep going.
            if self.isActive, self.engine === engine, await !engine.isSettled { self.resume() }
        }
    }

    /// Stops the layout while the view is off screen; positions are kept.
    func pause() {
        isActive = false
        running?.cancel()
        running = nil
        savePositions()
    }

    func stop() {
        pause()
        engine = nil
    }

    private func savePositions() {
        guard mode == .global, let data, let store else { return }
        for (local, global) in subset.nodes.enumerated() where local < positions.count {
            store.savedPositions[data.nodes[Int(global)].id] = positions[local]
        }
    }

    // MARK: Pointer

    /// The node under a point of the view.
    func node(at point: CGPoint) -> Int? {
        guard !positions.isEmpty else { return nil }
        let world = viewport.world(point, in: size)
        // At least a few points wide on screen, however far out the zoom.
        let minimum = Float(5 / viewport.scale)
        let cell = max(minimum, 20 * nodeScale) * 2
        if hitIndex?.frame != frame || hitIndex?.cell != cell {
            hitIndex = (frame, cell, GraphHitIndex(positions: positions, cell: cell))
        }
        return hitIndex?.index.node(at: world, positions: positions) { max(self.radius($0), minimum) }
    }

    func hover(at point: CGPoint?) {
        guard dragging == nil else { return }
        let node = point.flatMap(node(at:))
        guard node != hovered else { return }
        hovered = node
        highlighted = node.map { Set(neighbours[$0]).union([$0]) } ?? []
    }

    /// Starts dragging the node under `point`; false if there is none.
    func beginDrag(at point: CGPoint) -> Bool {
        guard let node = node(at: point) else { return false }
        dragging = node
        hovered = node
        highlighted = Set(neighbours[node]).union([node])
        drag(to: point)
        return true
    }

    func drag(to point: CGPoint) {
        guard let dragging, let engine else { return }
        let world = viewport.world(point, in: size)
        positions[dragging] = world
        frame += 1
        Task {
            await engine.pin(dragging, at: world)
            resume()
        }
    }

    func endDrag() {
        guard let node = dragging, let engine else { return }
        dragging = nil
        Task { await engine.unpin(node) }
    }

    var isDragging: Bool { dragging != nil }

    // MARK: Viewport

    func zoom(by factor: CGFloat, around point: CGPoint) {
        viewport.zoom(by: factor, around: point, in: size)
    }

    func pan(by delta: CGSize) { viewport.pan(by: delta) }

    func zoomToFit() {
        viewport = GraphViewport.fitting(positions, in: size)
    }

    func resetView() {
        viewport = GraphViewport()
    }

    /// Lays the graph out afresh from a new start.
    func relayout() {
        guard data != nil else { return }
        if mode == .global { store?.savedPositions = [:] }
        let current = subset
        subset = .empty
        replaceLayout(with: current, previous: [:])
    }

    /// Centres the view on the first match of the search.
    func revealFirstMatch() {
        guard let first = matches.min(), positions.indices.contains(first) else { return }
        let point = positions[first]
        viewport.scale = max(viewport.scale, 1.2)
        viewport.offset = CGSize(width: -CGFloat(point.x) * viewport.scale, height: -CGFloat(point.y) * viewport.scale)
        hovered = first
        highlighted = Set(neighbours[first]).union([first])
    }

    private func updateMatches() {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, let data else {
            matches = []
            return
        }
        matches = Set(subset.nodes.indices.filter { Self.matches(data.nodes[Int(subset.nodes[$0])], query: query) })
    }

    nonisolated static func matches(_ node: GraphData.Node, query: String) -> Bool {
        var tag: String?
        if query.hasPrefix("#") { tag = String(query.dropFirst()) }
        if query.lowercased().hasPrefix("tag:") { tag = String(query.dropFirst(4)).trimmingCharacters(in: ["#", " "]) }
        if let tag {
            let wanted = tag.lowercased()
            guard !wanted.isEmpty else { return false }
            // A prefix of a tag level matches as you type: "#pro" finds #project/x.
            return node.tags.contains { $0.hasPrefix(wanted) || $0.contains("/" + wanted) }
        }
        return node.name.localizedStandardContains(query) || node.path.localizedStandardContains(query)
    }
}
