import SwiftUI

/// The line between the sidebar and the editor; drag it to resize the sidebar.
/// The inspector on the other side uses it too, growing as it's dragged left.
struct SidebarResizeHandle: View {
    static let range: ClosedRange<Double> = 180...420

    @Binding var width: Double
    var range: ClosedRange<Double> = Self.range
    /// The resized pane is on the trailing side of the handle.
    var resizesTrailingPane = false
    @State private var startWidth: Double?

    var body: some View {
        Divider()
            .overlay {
                // A wider, invisible grab area centred on the line.
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                let delta = resizesTrailingPane ? -value.translation.width : value.translation.width
                                width = min(max(start + delta, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }
}
