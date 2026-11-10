import SwiftUI
import simd

/// Draws a `GraphSession` in one `Canvas`: edges as one path per style,
/// nodes as one path per style, both culled to the visible area, and
/// labels only where they can be read (zoomed in, or for the nodes in
/// focus). No view per node, so thousands of nodes draw as fast as a few.
struct GraphCanvas: View {
    let session: GraphSession

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            draw(in: &context, size: size)
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let positions = session.positions
        guard !positions.isEmpty, let data = session.data else { return }
        let viewport = session.viewport
        let scale = viewport.scale
        // A margin so nodes and labels at the edge aren't cut off.
        let visible = viewport.visibleWorld(in: size).insetBy(dx: -60 / scale, dy: -60 / scale)
        let focus = session.highlighted
        let isFocused = !focus.isEmpty
        let isLocal = session.subset.center != nil
        let accent = Color.accentColor
        let incoming = Color.orange

        func point(_ local: Int) -> CGPoint { viewport.screen(positions[local], in: size) }
        func inView(_ p: SIMD2<Float>) -> Bool { visible.contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) }

        // Edges, culled by their bounding box.
        var plain = Path(), lit = Path(), out = Path(), into = Path()
        var local: [Int32: Int] = [:]
        local.reserveCapacity(session.subset.nodes.count)
        for (offset, global) in session.subset.nodes.enumerated() { local[global] = offset }
        let center = session.subset.center.flatMap { local[$0] }
        for edge in session.subset.edges {
            guard let s = local[edge.source], let t = local[edge.target] else { continue }
            let a = positions[s], b = positions[t]
            let box = CGRect(x: CGFloat(min(a.x, b.x)), y: CGFloat(min(a.y, b.y)),
                             width: CGFloat(abs(a.x - b.x)), height: CGFloat(abs(a.y - b.y)))
            guard box.intersects(visible) else { continue }
            let from = point(s), to = point(t)
            if isFocused, focus.contains(s), focus.contains(t), session.hovered == s || session.hovered == t {
                lit.move(to: from); lit.addLine(to: to)
            } else if isLocal, s == center {
                out.move(to: from); out.addLine(to: to)
            } else if isLocal, t == center {
                into.move(to: from); into.addLine(to: to)
            } else {
                plain.move(to: from); plain.addLine(to: to)
            }
        }
        let width = max(0.5, min(1.2, scale))
        context.stroke(plain, with: .color(.secondary.opacity(isFocused ? 0.12 : 0.35)), lineWidth: width)
        context.stroke(out, with: .color(accent.opacity(isFocused ? 0.3 : 0.75)), lineWidth: width * 1.3)
        context.stroke(into, with: .color(incoming.opacity(isFocused ? 0.3 : 0.75)), lineWidth: width * 1.3)
        context.stroke(lit, with: .color(accent), lineWidth: width * 1.6)
        if scale > 0.6 || isLocal { drawArrows(in: &context, size: size, local: local, center: center) }

        // Nodes, one path per look. Tiny nodes are squares: cheaper, and
        // indistinguishable from circles that small.
        var styles: [NodeStyle: Path] = [:]
        var visibleNodes: [Int] = []
        for index in positions.indices where inView(positions[index]) {
            visibleNodes.append(index)
            let r = CGFloat(session.radius(index)) * scale
            let p = point(index)
            let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
            let style = style(of: index, data: data, isFocused: isFocused)
            if r < 1.5 {
                styles[style, default: Path()].addRect(rect)
            } else {
                styles[style, default: Path()].addEllipse(in: rect)
            }
        }
        for (style, path) in styles.sorted(by: { $0.key.layer < $1.key.layer }) {
            context.fill(path, with: .color(style.color(accent: accent, incoming: incoming)))
        }
        if !session.matches.isEmpty {
            var rings = Path()
            for index in visibleNodes where session.matches.contains(index) {
                let r = CGFloat(session.radius(index)) * scale + 3
                let p = point(index)
                rings.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
            context.stroke(rings, with: .color(accent), lineWidth: 1.5)
        }

        // Labels: everything when zoomed in on few enough nodes, otherwise
        // only the nodes in focus.
        let showAll = scale >= 0.75 && visibleNodes.count <= 400
        var drawn = 0
        for index in visibleNodes {
            let inFocus = focus.contains(index) || index == center || session.matches.contains(index)
            guard showAll || inFocus, drawn < 400, let node = session.node(index) else { continue }
            drawn += 1
            let r = CGFloat(session.radius(index)) * scale
            let p = point(index)
            let dimmed = isFocused && !focus.contains(index)
            // A long name is cut short unless it is the node being looked at.
            let isEmphasized = index == session.hovered || index == center
            let name = !isEmphasized && node.name.count > 34 ? String(node.name.prefix(32)) + "…" : node.name
            let text = Text(name)
                .font(.system(size: max(9, min(13, 11 * sqrt(scale))), weight: isEmphasized ? .semibold : .regular))
                .foregroundStyle(dimmed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
            context.draw(text, at: CGPoint(x: p.x, y: p.y + r + 3), anchor: .top)
        }
    }

    /// Arrowheads on the edges in focus (or, in a local graph, the centre's),
    /// pointing from the linking note to the linked one.
    private func drawArrows(in context: inout GraphicsContext, size: CGSize, local: [Int32: Int], center: Int?) {
        let positions = session.positions
        let viewport = session.viewport
        var heads = Path()
        for edge in session.subset.edges {
            guard let s = local[edge.source], let t = local[edge.target] else { continue }
            let relevant = (session.hovered.map { $0 == s || $0 == t } ?? false) || (center.map { $0 == s || $0 == t } ?? false)
            guard relevant else { continue }
            let from = viewport.screen(positions[s], in: size), to = viewport.screen(positions[t], in: size)
            let dx = to.x - from.x, dy = to.y - from.y
            let length = sqrt(dx * dx + dy * dy)
            let r = CGFloat(session.radius(t)) * viewport.scale
            guard length > r + 8 else { continue }
            let ux = dx / length, uy = dy / length
            let tip = CGPoint(x: to.x - ux * (r + 1), y: to.y - uy * (r + 1))
            let size: CGFloat = 6
            heads.move(to: tip)
            heads.addLine(to: CGPoint(x: tip.x - ux * size - uy * size * 0.5, y: tip.y - uy * size + ux * size * 0.5))
            heads.addLine(to: CGPoint(x: tip.x - ux * size + uy * size * 0.5, y: tip.y - uy * size - ux * size * 0.5))
            heads.closeSubpath()
        }
        context.fill(heads, with: .color(.secondary.opacity(0.8)))
    }

    private func style(of index: Int, data: GraphData, isFocused: Bool) -> NodeStyle {
        if index == session.hovered { return .hovered }
        if let relation = session.relation(index) {
            switch relation {
            case .center: return .center
            case .outgoing: return isFocused && !session.highlighted.contains(index) ? .dimmed : .outgoing
            case .incoming: return isFocused && !session.highlighted.contains(index) ? .dimmed : .incoming
            case .both: return isFocused && !session.highlighted.contains(index) ? .dimmed : .both
            }
        }
        if isFocused && !session.highlighted.contains(index) { return .dimmed }
        switch session.node(index)?.kind {
        case .attachment: return .attachment
        case .tag: return .tag
        case .unresolved: return .unresolved
        default: return isFocused ? .highlighted : .plain
        }
    }
}

/// How a node is painted; `layer` orders the fills, so focus is on top.
private enum NodeStyle: Hashable {
    case dimmed, unresolved, plain, attachment, tag, outgoing, incoming, both, highlighted, center, hovered

    var layer: Int {
        switch self {
        case .dimmed, .unresolved: 0
        case .plain, .attachment, .tag: 1
        case .outgoing, .incoming, .both: 2
        case .highlighted: 3
        case .center: 4
        case .hovered: 5
        }
    }

    func color(accent: Color, incoming: Color) -> Color {
        switch self {
        case .dimmed: .secondary.opacity(0.25)
        case .plain: .secondary.opacity(0.85)
        case .attachment: .teal.opacity(0.8)
        case .tag: .green.opacity(0.85)
        case .unresolved: .secondary.opacity(0.35)
        case .outgoing: accent.opacity(0.85)
        case .incoming: incoming.opacity(0.85)
        case .both: .purple.opacity(0.85)
        case .highlighted: accent.opacity(0.9)
        case .center, .hovered: accent
        }
    }
}
