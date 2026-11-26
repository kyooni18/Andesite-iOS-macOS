#if os(iOS)
import UIKit

/// A blur whose radius ramps from `maxRadius` at `edge` to nothing at the
/// opposite side, with no tint: the content behind keeps its colour and
/// only loses detail toward the edge. It is Core Animation's variable blur
/// filter on a backdrop layer, so the whole ramp is one GPU pass in the
/// render server, not per-frame work in the app. If the filter is
/// unavailable, a gradient-masked system material stands in.
public final class ProgressiveBlurView: UIVisualEffectView {
    private let edge: Edge
    private let maxRadius: CGFloat
    private var usesVariableBlur = false
    private let fallbackMask = CAGradientLayer()
    private var filter: NSObject?
    private var maskedHeight: CGFloat = -1

    /// When set, the blur is full strength from `edge` until this many
    /// points from the opposite side, then eases out over them, however tall
    /// the view is. When nil, the ramp is proportional to the height.
    public var fadeLength: CGFloat? {
        didSet { maskedHeight = -1; setNeedsLayout() }
    }

    public init(edge: Edge, maxRadius: CGFloat = 14) {
        self.edge = edge
        self.maxRadius = maxRadius
        super.init(effect: UIBlurEffect(style: .regular))
        isUserInteractionEnabled = false
        usesVariableBlur = installVariableBlur()
        if !usesVariableBlur {
            effect = UIBlurEffect(style: .systemUltraThinMaterial)
            fallbackMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
            fallbackMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
            layer.mask = fallbackMask
        }
    }

    /// Which side the blur is strongest at.
    public enum Edge: Sendable { case top, bottom }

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
              let backdrop = subviews.first else { return false }
        filter.setValue(maxRadius, forKey: "inputRadius")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        self.filter = filter
        backdrop.layer.setValue([filter], forKey: "filters")
        hideTint()
        return true
    }

    /// Only the backdrop blurs; the effect view's tint and grain layers are
    /// hidden, so there is no background colour.
    private func hideTint() {
        for view in subviews.dropFirst() { view.alpha = 0 }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if usesVariableBlur { hideTint() } else { fallbackMask.frame = bounds }
        updateMask()
    }

    /// The ramp for the current height (only rebuilt when it changes).
    private func updateMask() {
        let height = bounds.height
        guard height > 0, abs(height - maskedHeight) > 0.5 else { return }
        maskedHeight = height
        let (locations, alphas) = ramp(height: height)
        if let filter {
            filter.setValue(Self.maskImage(edge: edge, locations: locations, alphas: alphas), forKey: "inputMaskImage")
            // Re-set so the backdrop picks up the new mask.
            subviews.first?.layer.setValue([filter], forKey: "filters")
        } else {
            fallbackMask.colors = alphas.map { UIColor(white: 0, alpha: $0).cgColor }
            fallbackMask.locations = locations.map { NSNumber(value: Double($0)) }
        }
    }

    private func ramp(height: CGFloat) -> ([CGFloat], [CGFloat]) {
        guard let fadeLength else { return (Self.rampLocations, Self.rampAlphas) }
        // Solid, then the same eased tail squeezed into the fade.
        let start = max(0, min(1, 1 - fadeLength / height))
        let tail = zip(Self.rampLocations.dropFirst(), Self.rampAlphas.dropFirst()).map { location, alpha in
            (start + (location - Self.rampLocations[1]) / (1 - Self.rampLocations[1]) * (1 - start), alpha)
        }
        return ([0, start] + tail.dropFirst().map(\.0), [1, Self.rampAlphas[1]] + tail.dropFirst().map(\.1))
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // The backdrop samples at the screen's scale, so the blur is as sharp
        // (and cheap) as the pixels underneath.
        if usesVariableBlur, let window, let backdrop = subviews.first {
            backdrop.layer.setValue(window.screen.scale, forKey: "scale")
        }
    }

    /// The filter's mask: alpha is the blur strength at that point. It is
    /// stretched over the view, so a thin strip is enough.
    private static func maskImage(edge: Edge, locations: [CGFloat], alphas: [CGFloat]) -> CGImage? {
        let height = 256
        guard let context = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(),
                                        colorComponents: alphas.flatMap { [0, $0] },
                                        locations: locations, count: locations.count) else { return nil }
        // Core Graphics' origin is bottom left.
        let edgePoint = CGPoint(x: 0, y: edge == .top ? CGFloat(height) : 0)
        let innerPoint = CGPoint(x: 0, y: edge == .top ? 0 : CGFloat(height))
        context.drawLinearGradient(gradient, start: edgePoint, end: innerPoint, options: [])
        return context.makeImage()
    }
}
#endif
