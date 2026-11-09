import CoreGraphics
import simd

/// Where the graph's world (layout coordinates, origin in the middle) is on
/// screen: a zoom, and an offset of the world's origin from the view's centre.
nonisolated struct GraphViewport: Equatable, Sendable {
    static let scaleRange: ClosedRange<CGFloat> = 0.03...8

    var scale: CGFloat = 1
    var offset: CGSize = .zero

    func screen(_ p: SIMD2<Float>, in size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(p.x) * scale + size.width / 2 + offset.width,
                y: CGFloat(p.y) * scale + size.height / 2 + offset.height)
    }

    func world(_ point: CGPoint, in size: CGSize) -> SIMD2<Float> {
        SIMD2(Float((point.x - size.width / 2 - offset.width) / scale),
              Float((point.y - size.height / 2 - offset.height) / scale))
    }

    /// The part of the world on screen.
    func visibleWorld(in size: CGSize) -> CGRect {
        let topLeft = world(.zero, in: size)
        return CGRect(x: CGFloat(topLeft.x), y: CGFloat(topLeft.y), width: size.width / scale, height: size.height / scale)
    }

    /// Zooms by `factor`, keeping the world point under `anchor` where it is.
    mutating func zoom(by factor: CGFloat, around anchor: CGPoint, in size: CGSize) {
        let fixed = world(anchor, in: size)
        scale = min(max(scale * factor, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        let moved = screen(fixed, in: size)
        offset.width += anchor.x - moved.x
        offset.height += anchor.y - moved.y
    }

    mutating func pan(by delta: CGSize) {
        offset.width += delta.width
        offset.height += delta.height
    }

    /// Shows all of `points` with a margin.
    static func fitting(_ points: some Collection<SIMD2<Float>>, in size: CGSize, margin: CGFloat = 40) -> GraphViewport {
        guard let first = points.first, size.width > 0, size.height > 0 else { return GraphViewport() }
        var low = first, high = first
        for point in points {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        let width = CGFloat(high.x - low.x), height = CGFloat(high.y - low.y)
        let scale = min((size.width - 2 * margin) / max(width, 1), (size.height - 2 * margin) / max(height, 1))
        let clamped = min(max(scale, scaleRange.lowerBound), 2)
        let middle = (low + high) / 2
        return GraphViewport(scale: clamped, offset: CGSize(width: -CGFloat(middle.x) * clamped, height: -CGFloat(middle.y) * clamped))
    }
}

/// A grid over node positions for finding the node under the pointer
/// without testing every node.
nonisolated struct GraphHitIndex {
    private let cell: Float
    private var buckets: [SIMD2<Int32>: [Int32]] = [:]

    init(positions: [SIMD2<Float>], cell: Float) {
        self.cell = max(cell, 1)
        buckets.reserveCapacity(positions.count)
        for (index, p) in positions.enumerated() {
            buckets[key(p), default: []].append(Int32(index))
        }
    }

    /// The nearest node within `radius(node)` of `point`.
    func node(at point: SIMD2<Float>, positions: [SIMD2<Float>], radius: (Int) -> Float) -> Int? {
        let center = key(point)
        var best: (index: Int, distance: Float)?
        for dx in -1...1 {
            for dy in -1...1 {
                for index in buckets[center &+ SIMD2(Int32(dx), Int32(dy))] ?? [] {
                    let i = Int(index)
                    let distance = simd_distance(positions[i], point)
                    if distance <= radius(i), distance < (best?.distance ?? .infinity) { best = (i, distance) }
                }
            }
        }
        return best?.index
    }

    private func key(_ p: SIMD2<Float>) -> SIMD2<Int32> {
        guard p.x.isFinite, p.y.isFinite else { return .zero }
        return SIMD2(Int32(clamping: Int((p.x / cell).rounded(.down))), Int32(clamping: Int((p.y / cell).rounded(.down))))
    }
}
