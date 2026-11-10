import Foundation

/// A deliberate flick wins; a slower release settles near the halfway point.
nonisolated enum SidebarSnap {
    static func opens(progress: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        if abs(velocity) >= 450 { return velocity > 0 }
        let projected = min(1, max(0, progress)) + velocity / max(width, 1) * 0.12
        return projected >= 0.5
    }
}
