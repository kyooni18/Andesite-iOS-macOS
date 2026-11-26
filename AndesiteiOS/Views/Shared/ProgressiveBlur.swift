import SwiftUI
import AndesiteMarkdownUI

/// SwiftUI face of `ProgressiveBlurView`: a tint-free blur that ramps from
/// full at `edge` to nothing.
struct ProgressiveBlur: UIViewRepresentable {
    var edge: VerticalEdge
    var maxRadius: CGFloat = 14

    func makeUIView(context: Context) -> ProgressiveBlurView {
        ProgressiveBlurView(edge: edge == .top ? .top : .bottom, maxRadius: maxRadius)
    }

    func updateUIView(_ view: ProgressiveBlurView, context: Context) {}
}
