import Foundation
import simd

/// The forces' tunable strengths, shared by every graph view.
nonisolated struct ForceSettings: Equatable, Sendable {
    /// Rest length of a link, in points at 100% zoom.
    var linkDistance: Float = 70
    /// How hard nodes push each other apart.
    var repulsion: Float = 260
    /// How hard everything is pulled towards the middle (0 to 1).
    var centerStrength: Float = 0.05
}

/// A force-directed layout stepped like d3-force: links pull linked nodes
/// to `linkDistance`, every node repels every other (Barnes–Hut, so a
/// step is O(n log n)), and a weak force pulls everything to the origin.
/// `alpha` cools with each step so the layout settles; nudging it back up
/// (a drag, a new node) re-animates from where things are. A value type,
/// stepped off the main actor by `GraphLayoutEngine`.
nonisolated struct ForceSimulation: Sendable {
    private(set) var positions: [SIMD2<Float>]
    private var velocities: [SIMD2<Float>]
    private let sources: [Int32]
    private let targets: [Int32]
    private let linkBias: [Float]
    private let linkStrength: [Float]
    var settings: ForceSettings
    private(set) var alpha: Float
    /// Alpha holds at this while something is being dragged.
    var alphaTarget: Float = 0
    /// Nodes held in place (by index), while dragged.
    var pinned: [Int: SIMD2<Float>] = [:]
    private var tree = BarnesHutTree()

    static let alphaMin: Float = 0.002
    private static let alphaDecay: Float = 1 - pow(0.001, 1 / 300)
    private static let velocityDecay: Float = 0.4

    /// `initial` gives known positions (nil where a node is new); new
    /// nodes start next to a placed neighbour, or on a spiral.
    init(count: Int, edges: [(Int32, Int32)], initial: [SIMD2<Float>?] = [], settings: ForceSettings, alpha: Float = 1) {
        self.settings = settings
        self.alpha = alpha
        sources = edges.map(\.0)
        targets = edges.map(\.1)
        var links = [Int](repeating: 0, count: count)
        for (source, target) in edges {
            links[Int(source)] += 1
            links[Int(target)] += 1
        }
        linkBias = edges.map { Float(links[Int($0.0)]) / Float(links[Int($0.0)] + links[Int($0.1)]) }
        linkStrength = edges.map { 1 / Float(max(min(links[Int($0.0)], links[Int($0.1)]), 1)) }
        velocities = Array(repeating: .zero, count: count)
        positions = Self.seed(count: count, edges: edges, initial: initial, spacing: settings.linkDistance)
    }

    var isSettled: Bool { alpha < Self.alphaMin && alphaTarget == 0 && pinned.isEmpty }

    /// Re-animates without starting over.
    mutating func reheat(_ value: Float) { alpha = max(alpha, value) }

    mutating func tick() {
        alpha += (alphaTarget - alpha) * Self.alphaDecay
        applyLinks()
        applyRepulsion()
        let pull = settings.centerStrength * alpha
        for i in positions.indices {
            if let pin = pinned[i] {
                positions[i] = pin
                velocities[i] = .zero
                continue
            }
            velocities[i] -= positions[i] * pull
            velocities[i] *= 1 - Self.velocityDecay
            positions[i] += velocities[i]
        }
    }

    private mutating func applyLinks() {
        let distance = settings.linkDistance
        for k in sources.indices {
            let s = Int(sources[k]), t = Int(targets[k])
            var d = positions[t] + velocities[t] - positions[s] - velocities[s]
            if d == .zero { d = Self.jitter(k) }
            let length = simd_length(d)
            d *= (length - distance) / length * alpha * linkStrength[k]
            velocities[t] -= d * linkBias[k]
            velocities[s] += d * (1 - linkBias[k])
        }
    }

    private mutating func applyRepulsion() {
        guard positions.count > 1 else { return }
        tree.build(positions)
        let strength = -settings.repulsion * alpha
        for i in positions.indices where pinned[i] == nil {
            velocities[i] += tree.force(on: i, positions: positions, strength: strength)
        }
    }

    private static func jitter(_ seed: Int) -> SIMD2<Float> {
        let angle = Float(seed) * 2.399963
        return SIMD2(cos(angle), sin(angle)) * 1e-3
    }

    private static func seed(count: Int, edges: [(Int32, Int32)], initial: [SIMD2<Float>?], spacing: Float) -> [SIMD2<Float>] {
        var result = [SIMD2<Float>?](repeating: nil, count: count)
        for (index, position) in initial.prefix(count).enumerated() { result[index] = position }
        // New nodes beside a node already placed, so additions don't fly in from afar.
        var neighbours = [[Int32]](repeating: [], count: count)
        for (source, target) in edges {
            neighbours[Int(source)].append(target)
            neighbours[Int(target)].append(source)
        }
        let placed = result.compactMap { $0 }.count
        for index in 0..<count where result[index] == nil && placed > 0 {
            if let anchor = neighbours[index].lazy.compactMap({ result[Int($0)] }).first {
                result[index] = anchor + jitter(index * 7 + 3) * 1e3 * spacing / 10
            }
        }
        // The rest on a phyllotaxis spiral, as d3 does.
        var spiral = 0
        return result.map { position in
            if let position { return position }
            defer { spiral += 1 }
            let radius = spacing / 7 * sqrt(0.5 + Float(spiral)) * 1.5
            let angle = Float(spiral) * Float.pi * (3 - sqrt(5))
            return SIMD2(radius * cos(angle), radius * sin(angle))
        }
    }
}

/// A quadtree over node positions, rebuilt each step, that sums far-away
/// nodes into their centre of mass (Barnes–Hut). Flat arrays, no
/// per-node allocation.
nonisolated struct BarnesHutTree: Sendable {
    private var originX: [Float] = []
    private var originY: [Float] = []
    private var size: [Float] = []
    private var mass: [Float] = []
    private var sumX: [Float] = []
    private var sumY: [Float] = []
    private var parent: [Int32] = []
    /// Four per quad; -1 where there is no child.
    private var children: [Int32] = []
    /// A leaf's first point, -1 for an empty leaf, -2 for an inner quad.
    private var first: [Int32] = []
    /// Per point: the next point in the same leaf (coincident points), or -1.
    private var next: [Int32] = []

    private static let theta2: Float = 0.81
    private static let minimumDistance2: Float = 1

    mutating func build(_ points: [SIMD2<Float>]) {
        originX.removeAll(keepingCapacity: true); originY.removeAll(keepingCapacity: true)
        size.removeAll(keepingCapacity: true); mass.removeAll(keepingCapacity: true)
        sumX.removeAll(keepingCapacity: true); sumY.removeAll(keepingCapacity: true)
        parent.removeAll(keepingCapacity: true); children.removeAll(keepingCapacity: true)
        first.removeAll(keepingCapacity: true)
        next = [Int32](repeating: -1, count: points.count)
        var low = points[0], high = points[0]
        for point in points {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        let extent = max(high.x - low.x, high.y - low.y) + 1
        addQuad(x: low.x - 0.5, y: low.y - 0.5, size: extent + 1, parent: -1)
        for index in points.indices { insert(Int32(index), points) }
        // Children come after their parents, so one backwards pass sums them up.
        for quad in stride(from: mass.count - 1, through: 0, by: -1) {
            if first[quad] >= 0 {
                var point = first[quad]
                while point >= 0 {
                    mass[quad] += 1
                    sumX[quad] += points[Int(point)].x
                    sumY[quad] += points[Int(point)].y
                    point = next[Int(point)]
                }
            }
            let up = Int(parent[quad])
            if up >= 0 {
                mass[up] += mass[quad]
                sumX[up] += sumX[quad]
                sumY[up] += sumY[quad]
            }
        }
    }

    func force(on index: Int, positions points: [SIMD2<Float>], strength: Float) -> SIMD2<Float> {
        let p = points[index]
        var force = SIMD2<Float>.zero
        var stack: [Int32] = [0]
        stack.reserveCapacity(64)
        while let quad = stack.popLast().map(Int.init) {
            guard mass[quad] > 0 else { continue }
            if first[quad] == -2 {
                let center = SIMD2(sumX[quad], sumY[quad]) / mass[quad]
                let d = center - p
                let l2 = simd_length_squared(d)
                if size[quad] * size[quad] / Self.theta2 < l2 {
                    force += d * (strength * mass[quad] / max(l2, Self.minimumDistance2))
                } else {
                    for child in children[quad * 4 ..< quad * 4 + 4] where child >= 0 { stack.append(child) }
                }
            } else {
                var other = first[quad]
                while other >= 0 {
                    if Int(other) != index {
                        var d = points[Int(other)] - p
                        if d == .zero { d = SIMD2(Float(other % 7) - 3, Float(index % 5) - 2) * 1e-3 }
                        let l2 = simd_length_squared(d)
                        force += d * (strength / max(l2, Self.minimumDistance2))
                    }
                    other = next[Int(other)]
                }
            }
        }
        return force
    }

    @discardableResult
    private mutating func addQuad(x: Float, y: Float, size side: Float, parent up: Int32) -> Int32 {
        originX.append(x); originY.append(y); size.append(side)
        mass.append(0); sumX.append(0); sumY.append(0)
        parent.append(up)
        children.append(contentsOf: [-1, -1, -1, -1])
        first.append(-1)
        return Int32(mass.count - 1)
    }

    private mutating func insert(_ point: Int32, _ points: [SIMD2<Float>]) {
        var quad = 0
        let p = points[Int(point)]
        while true {
            switch first[quad] {
            case -1:
                first[quad] = point
                return
            case -2:
                quad = Int(child(of: quad, for: p))
            default:
                let resident = first[quad]
                // Coincident points (or a quad too small to split) share the leaf.
                if points[Int(resident)] == p || size[quad] < 1e-2 {
                    next[Int(point)] = resident
                    first[quad] = point
                    return
                }
                first[quad] = -2
                let moved = child(of: quad, for: points[Int(resident)])
                first[Int(moved)] = resident
            }
        }
    }

    /// The child quad of `quad` that holds `p`, made if needed.
    private mutating func child(of quad: Int, for p: SIMD2<Float>) -> Int32 {
        let half = size[quad] / 2
        let right = p.x >= originX[quad] + half, lower = p.y >= originY[quad] + half
        let slot = quad * 4 + (right ? 1 : 0) + (lower ? 2 : 0)
        if children[slot] < 0 {
            children[slot] = addQuad(x: originX[quad] + (right ? half : 0), y: originY[quad] + (lower ? half : 0),
                                     size: half, parent: Int32(quad))
        }
        return children[slot]
    }
}
