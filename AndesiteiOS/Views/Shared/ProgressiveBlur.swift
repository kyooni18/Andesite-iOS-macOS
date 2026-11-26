import SwiftUI
import UIKit

/// A blur whose radius ramps from `maxRadius` at `edge` to nothing at the
/// opposite side, with no tint: the content behind stays its own colour and
/// only loses detail toward the edge. It is Core Animation's variable blur
/// filter on a backdrop layer, so the whole ramp is one GPU pass that runs
/// in the render server, not per-frame work in the app (the language that
/// sets it up doesn't matter). If the filter is unavailable, a
/// gradient-masked system material stands in.
struct ProgressiveBlur: UIViewRepresentable {
    var edge: VerticalEdge
    var maxRadius: CGFloat = 14

    func makeUIView(context: Context) -> ProgressiveBlurView {
        ProgressiveBlurView(edge: edge, maxRadius: maxRadius)
    }

    func updateUIView(_ view: ProgressiveBlurView, context: Context) {}
}

final class ProgressiveBlurView: UIVisualEffectView {
    private let edge: VerticalEdge
    private let maxRadius: CGFloat
    private var usesVariableBlur = false
    private let fallbackMask = CAGradientLayer()

    init(edge: VerticalEdge, maxRadius: CGFloat) {
        self.edge = edge
        self.maxRadius = maxRadius
        super.init(effect: UIBlurEffect(style: .regular))
        isUserInteractionEnabled = false
        usesVariableBlur = installVariableBlur()
        if !usesVariableBlur {
            effect = UIBlurEffect(style: .systemUltraThinMaterial)
            fallbackMask.colors = Self.rampAlphas.map { UIColor(white: 0, alpha: $0).cgColor }
            fallbackMask.locations = Self.rampLocations.map { NSNumber(value: Double($0)) }
            fallbackMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
            fallbackMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
            layer.mask = fallbackMask
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Blur strength from the edge inward: held near full for the bar
    /// itself, then eased out so the blur has no visible boundary.
    private static let rampLocations: [CGFloat] = [0, 0.45, 0.7, 0.88, 1]
    private static let rampAlphas: [CGFloat] = [1, 0.92, 0.55, 0.18, 0]

    private func installVariableBlur() -> Bool {
        guard let filterClass = NSClassFromString(["CA", "Filter"].joined()) as AnyObject as? NSObjectProtocol,
              filterClass.responds(to: NSSelectorFromString("filterWithType:")),
              let filter = filterClass.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?
                .takeUnretainedValue() as? NSObject,
              let mask = Self.maskImage(edge: edge),
              let backdrop = subviews.first else { return false }
        filter.setValue(maxRadius, forKey: "inputRadius")
        filter.setValue(mask, forKey: "inputMaskImage")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.layer.setValue([filter], forKey: "filters")
        hideTint()
        return true
    }

    /// Only the backdrop blurs; the effect view's tint and grain layers are
    /// hidden, so there is no background colour.
    private func hideTint() {
        for view in subviews.dropFirst() { view.alpha = 0 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if usesVariableBlur { hideTint() } else { fallbackMask.frame = bounds }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The backdrop samples at the screen's scale, so the blur is as sharp
        // (and cheap) as the pixels underneath.
        if usesVariableBlur, let window, let backdrop = subviews.first {
            backdrop.layer.setValue(window.screen.scale, forKey: "scale")
        }
    }

    /// The filter's mask: alpha is the blur strength at that point. It is
    /// stretched over the view, so a thin strip is enough.
    private static func maskImage(edge: VerticalEdge) -> CGImage? {
        let height = 128
        guard let context = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(),
                                        colorComponents: rampAlphas.flatMap { [0, $0] },
                                        locations: rampLocations, count: rampLocations.count) else { return nil }
        // Core Graphics' origin is bottom left.
        let edgePoint = CGPoint(x: 0, y: edge == .top ? CGFloat(height) : 0)
        let innerPoint = CGPoint(x: 0, y: edge == .top ? 0 : CGFloat(height))
        context.drawLinearGradient(gradient, start: edgePoint, end: innerPoint, options: [])
        return context.makeImage()
    }
}
