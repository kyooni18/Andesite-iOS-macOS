#if os(iOS)
import UIKit

/// A blur whose radius ramps from `maxRadius` at `edge` to nothing at the
/// opposite side, with no tint: the content behind keeps its colour and
/// only loses detail toward the edge.
///
/// It is Core Animation's private variable blur filter on a backdrop layer
/// that this view owns (its own layer is a `CABackdropLayer`), so the whole
/// ramp is one GPU pass in the render server. Owning the backdrop is what
/// keeps it stable: a `UIVisualEffectView`'s backdrop is UIKit's, and UIKit
/// rebuilds or resets it on trait changes, Reduce Transparency, returning
/// from the background and effect changes, silently dropping the filter.
/// If the private classes are missing, a gradient-masked system material
/// stands in.
public final class ProgressiveBlurView: UIView {
    private let edge: Edge
    private let maxRadius: CGFloat
    private var maskedHeight: CGFloat = -1
    /// Set only when the variable blur is unavailable.
    private var fallback: UIVisualEffectView?
    private let fallbackMask = CAGradientLayer()

    private static let filterName = "variableBlur"
    private static let backdropClass: AnyClass? = NSClassFromString(["CA", "Backdrop", "Layer"].joined())

    public override class var layerClass: AnyClass { backdropClass ?? CALayer.self }

    /// When set, the blur is full strength from `edge` until this many
    /// points from the opposite side, then eases out over them, however tall
    /// the view is. When nil, the ramp is proportional to the height.
    public var fadeLength: CGFloat? {
        didSet { maskedHeight = -1; setNeedsLayout() }
    }

    public init(edge: Edge, maxRadius: CGFloat = 14) {
        self.edge = edge
        self.maxRadius = maxRadius
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        if Self.backdropClass != nil, let filter = makeFilter() {
            layer.filters = [filter]
        } else {
            let effectView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
            effectView.isUserInteractionEnabled = false
            fallbackMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
            fallbackMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
            effectView.layer.mask = fallbackMask
            addSubview(effectView)
            fallback = effectView
        }
    }

    /// Which side the blur is strongest at.
    public enum Edge: Sendable { case top, bottom }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Blur strength from the edge inward for the proportional ramp: held
    /// near full for the bar itself, then eased out so the blur has no
    /// visible boundary.
    private static let rampLocations: [CGFloat] = [0, 0.45, 0.7, 0.88, 1]
    private static let rampAlphas: [CGFloat] = [1, 0.92, 0.55, 0.18, 0]

    /// Steps used to sample the fade curve. Enough that the eased curve
    /// reads as continuous rather than as bands.
    private static let fadeSteps = 16

    private func makeFilter() -> NSObject? {
        guard let filterClass = NSClassFromString(["CA", "Filter"].joined()) as AnyObject as? NSObjectProtocol,
              filterClass.responds(to: NSSelectorFromString("filterWithType:")),
              let filter = filterClass.perform(NSSelectorFromString("filterWithType:"), with: Self.filterName)?
                .takeUnretainedValue() as? NSObject else { return nil }
        filter.setValue(Self.filterName, forKey: "name")
        filter.setValue(maxRadius, forKey: "inputRadius")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if let fallback {
            fallback.frame = bounds
            fallbackMask.frame = bounds
        }
        updateMask()
    }

    /// The ramp for the current height (only rebuilt when it changes).
    private func updateMask() {
        let height = bounds.height
        guard height > 0, abs(height - maskedHeight) > 0.5 else { return }
        maskedHeight = height
        let (locations, alphas) = ramp(height: height)
        if fallback == nil {
            // Through the layer's key path, so the attached filter updates in
            // place instead of being rebuilt.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.setValue(Self.maskImage(edge: edge, locations: locations, alphas: alphas),
                           forKeyPath: "filters.\(Self.filterName).inputMaskImage")
            CATransaction.commit()
        } else {
            fallbackMask.colors = alphas.map { UIColor(white: 0, alpha: $0).cgColor }
            fallbackMask.locations = locations.map { NSNumber(value: Double($0)) }
        }
    }

    private func ramp(height: CGFloat) -> ([CGFloat], [CGFloat]) {
        guard let fadeLength else { return (Self.rampLocations, Self.rampAlphas) }
        // Solid, then a smoothstep fade over `fadeLength`. The smoothstep has
        // zero slope at both ends, so the blur starts and finishes gently
        // instead of dropping off at a point.
        let fade = min(max(fadeLength, 1), height)
        let start = max(0, min(1, 1 - fade / height))
        var locations: [CGFloat] = [0, start]
        var alphas: [CGFloat] = [1, 1]
        for step in 1...Self.fadeSteps {
            let t = CGFloat(step) / CGFloat(Self.fadeSteps)
            locations.append(start + t * (1 - start))
            alphas.append(1 - t * t * (3 - 2 * t))
        }
        return (locations, alphas)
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
