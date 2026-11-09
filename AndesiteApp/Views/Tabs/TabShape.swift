import SwiftUI

/// A tab's outline: rounded top corners, and bottom corners that flare
/// outward into the strip's baseline. Open (no bottom edge) for stroking.
nonisolated struct TabShape: Shape {
    static let flare: CGFloat = 6
    var radius: CGFloat = 7
    var closed = true

    func path(in rect: CGRect) -> Path {
        let f = Self.flare, r = radius
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + f, y: rect.maxY - f),
                          control: CGPoint(x: rect.minX + f, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + f, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + f + r, y: rect.minY),
                          control: CGPoint(x: rect.minX + f, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - f - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - f, y: rect.minY + r),
                          control: CGPoint(x: rect.maxX - f, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - f, y: rect.maxY - f))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                          control: CGPoint(x: rect.maxX - f, y: rect.maxY))
        if closed { path.closeSubpath() }
        return path
    }
}
