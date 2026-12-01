#if os(iOS)
import UIKit

/// A blur whose radius ramps from `maxRadius` at `edge` to nothing at the
/// opposite side, with no tint: the content behind keeps its colour and
/// only loses detail toward the edge. It is Core Animation's variable blur
/// filter on a backdrop layer, so the whole ramp is one GPU pass in the
/// render server, not per-frame work in the app. If the filter is
/// unavailable, a gradient-masked system material stands in.
///
/// The filter is re-attached on every layout and window change, because
/// UIKit can replace the backdrop layer (for example when the view joins a
/// new window), and a replaced backdrop silently loses its filter.
public final class ProgressiveBlurView: UIVisualEffectView {
    private let edge: Edge
    private let maxRadius: CGFloat
    private let fallbackMask = CAGradientLayer()
    private var filter: NSObject?
    private var usesVariableBlur = false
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
        super.init(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        isUserInteractionEnabled = false
        fallbackMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
        fallbackMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
        // Until the variable blur attaches on the first layout, the masked
        // material stands in, so the bar never flashes a solid blur.
        layer.mask = fallbackMask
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
              let filter = filterClass.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?
                .takeUnretainedValue() as? NSObject else { return nil }
        filter.setValue(maxRadius, forKey: "inputRadius")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }

    /// Puts the filter on the current backdrop. False when there is no
    /// filter or no backdrop to hold it.
    private func attachVariableBlur() -> Bool {
        if filter == nil { filter = makeFilter() }
        guard let filter, let backdrop = subviews.first else { return false }
        // Only the backdrop blurs; the effect view's tint and grain layers are
        // hidden, so there is no background colour.
        for view in subviews.dropFirst() where view.alpha != 0 { view.alpha = 0 }
        // Already on this backdrop: setting the filters again would make the
        // render server rebuild the blur on every layout pass.
        if let current = backdrop.layer.filters as? [NSObject], current.count == 1, current[0] === filter {
            return true
        }
        backdrop.layer.setValue([filter], forKey: "filters")
        // The backdrop samples at the screen's scale, so the blur is as sharp
        // (and cheap) as the pixels underneath.
        if let scale = window?.screen.scale { backdrop.layer.setValue(scale, forKey: "scale") }
        return true
    }

    /// Switches between the variable blur and the masked material, and resets
    /// the mask so it is rebuilt for the new mode.
    private func setVariableBlur(_ on: Bool) {
        guard on != usesVariableBlur else { return }
        usesVariableBlur = on
        maskedHeight = -1
        if on {
            effect = UIBlurEffect(style: .regular)
            layer.mask = nil
        } else {
            effect = UIBlurEffect(style: .systemUltraThinMaterial)
            layer.mask = fallbackMask
            for view in subviews.dropFirst() { view.alpha = 1 }
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        setVariableBlur(attachVariableBlur())
        fallbackMask.frame = bounds
        updateMask()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // A new window can bring a new backdrop, so the filter is attached again.
        setNeedsLayout()
    }

    /// The ramp for the current height (only rebuilt when it changes).
    private func updateMask() {
        let height = bounds.height
        guard height > 0, abs(height - maskedHeight) > 0.5 else { return }
        maskedHeight = height
        let (locations, alphas) = ramp(height: height)
        if usesVariableBlur, let filter {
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
