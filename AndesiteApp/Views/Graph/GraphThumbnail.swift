import SwiftUI
import simd

/// A tab's graph drawn small: its current layout fitted to the card, links
/// as hairlines and notes as dots, the local graph's centre in the accent.
/// Not interactive; it shows the same session the tab does.
struct GraphThumbnail: View {
    let session: GraphSession

    var body: some View {
        Canvas { context, size in
            let positions = session.positions
            guard positions.count > 0 else { return }
            var lo = positions[0], hi = positions[0]
            for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            let span = simd_max(hi - lo, SIMD2(1, 1))
            let inset: CGFloat = 8
            let scale = min((size.width - inset * 2) / CGFloat(span.x), (size.height - inset * 2) / CGFloat(span.y))
            let mid = (lo + hi) / 2
            func point(_ p: SIMD2<Float>) -> CGPoint {
                CGPoint(x: size.width / 2 + CGFloat(p.x - mid.x) * scale,
                        y: size.height / 2 + CGFloat(p.y - mid.y) * scale)
            }
            var local: [Int32: Int] = [:]
            for (offset, global) in session.subset.nodes.enumerated() { local[global] = offset }
            var edges = Path()
            for edge in session.subset.edges {
                guard let s = local[edge.source], let t = local[edge.target],
                      s < positions.count, t < positions.count else { continue }
                edges.move(to: point(positions[s]))
                edges.addLine(to: point(positions[t]))
            }
            context.stroke(edges, with: .color(.secondary.opacity(0.35)), lineWidth: 0.5)
            let radius: CGFloat = positions.count > 400 ? 1 : 2
            var dots = Path()
            for p in positions {
                let c = point(p)
                dots.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(dots, with: .color(.secondary))
            if let center = session.subset.center.flatMap({ local[$0] }), center < positions.count {
                let c = point(positions[center])
                context.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.accentColor))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel("Graph of \(session.nodeCount) notes")
    }
}
