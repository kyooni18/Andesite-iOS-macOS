import SwiftUI

/// The line between the sidebar and the editor; drag it to resize the sidebar.
struct SidebarResizeHandle: View {
    static let range: ClosedRange<Double> = 180...420

    @Binding var width: Double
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
                                width = min(max(start + value.translation.width, Self.range.lowerBound),
                                            Self.range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }
}
