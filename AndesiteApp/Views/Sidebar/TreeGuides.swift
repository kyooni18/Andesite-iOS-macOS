import SwiftUI

/// The depth guides left of a tree row: a vertical line for each ancestor
/// that has later siblings, and the row's own line, which curves into the
/// row (and continues down unless the row is its folder's last item).
nonisolated struct TreeGuides: Shape {
    static let indent: CGFloat = 14

    let depth: Int
    let continues: [Bool]
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard depth > 0 else { return path }
        let indent = Self.indent
        for (column, passes) in continues.enumerated() where passes {
            let x = CGFloat(column) * indent + indent / 2
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        let x = CGFloat(depth - 1) * indent + indent / 2
        let radius: CGFloat = 5
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x, y: rect.midY - radius))
        path.addQuadCurve(to: CGPoint(x: x + radius, y: rect.midY), control: CGPoint(x: x, y: rect.midY))
        path.addLine(to: CGPoint(x: x + indent / 2 + 2, y: rect.midY))
        if !isLast {
            path.move(to: CGPoint(x: x, y: rect.midY - radius))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        return path
    }

    static func width(depth: Int) -> CGFloat { CGFloat(depth) * indent }
}
