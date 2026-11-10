#if os(iOS)
import UIKit

/// The Mac's tag pills on iOS: each `#tag` drawn in the accent colour (a
/// TextKit rendering attribute, so the text and the engine's styling are
/// untouched) on a soft capsule that scrolls with the text.
@MainActor
final class TagPillControllerIOS {
    var color: UIColor = .tintColor {
        didSet { if color != oldValue { pillView.color = color; changed() } }
    }
    private weak var textView: UITextView?
    private let pillView = TagPillViewIOS()
    private var tinted: [NSTextRange] = []
    private(set) var tags: [InlineTags.Match] = []
    private var pending = false

    func attach(to textView: UITextView) {
        guard textView !== self.textView else { return }
        NotificationCenter.default.removeObserver(self)
        self.textView = textView
        textView.insertSubview(pillView, at: 0)
        NotificationCenter.default.addObserver(self, selector: #selector(changed),
                                               name: UITextView.textDidChangeNotification, object: textView)
        changed()
    }

    /// The tag at a character, if there is one.
    func tag(at index: Int) -> String? {
        tags.first { NSLocationInRange(index, $0.range) }?.name
    }

    /// Coalesces bursts of edits into one update after the engine restyles.
    @objc func changed() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.update()
        }
    }

    private func update() {
        guard let textView, let layout = textView.textLayoutManager,
              let content = layout.textContentManager else { return }
        for range in tinted { layout.removeRenderingAttribute(.foregroundColor, for: range) }
        tinted = []
        tags = InlineTags.matches(in: textView.text ?? "")
        let origin = CGPoint(x: textView.textContainerInset.left, y: textView.textContainerInset.top)
        let start = layout.documentRange.location
        var rects: [CGRect] = []
        for match in tags {
            guard let from = content.location(start, offsetBy: match.range.location),
                  let to = content.location(from, offsetBy: match.range.length),
                  let range = NSTextRange(location: from, end: to) else { continue }
            layout.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in
                rects.append(frame.offsetBy(dx: origin.x, dy: origin.y))
                return true
            }
            layout.addRenderingAttribute(.foregroundColor, value: color, for: range)
            tinted.append(range)
        }
        pillView.frame = CGRect(origin: .zero, size: CGSize(width: textView.bounds.width,
                                                            height: max(textView.contentSize.height, textView.bounds.height)))
        pillView.pills = rects
    }

    private var lastSize: CGSize = .zero

    /// As the text view scrolls: when layout has moved the text (a new
    /// width, the rest of the note laid out), redraw the pills.
    func scrolled() {
        guard let textView else { return }
        let size = CGSize(width: textView.bounds.width, height: textView.contentSize.height)
        guard size != lastSize else { return }
        lastSize = size
        changed()
    }
}

final class TagPillViewIOS: UIView {
    var pills: [CGRect] = [] { didSet { shapes = Self.capsules(around: pills); setNeedsDisplay() } }
    var color: UIColor = .tintColor { didSet { setNeedsDisplay() } }
    private var shapes: [CGRect] = []

    static let padding: CGFloat = 4
    static let gap: CGFloat = 3

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        color.withAlphaComponent(0.18).setFill()
        for pill in shapes where pill.intersects(rect) {
            UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2).fill()
        }
    }

    /// Padded capsules; neighbours on a line keep `gap` between them.
    static func capsules(around rects: [CGRect]) -> [CGRect] {
        var shapes = rects.map { $0.insetBy(dx: -padding, dy: 1) }
        let order = shapes.indices.sorted { (shapes[$0].midY, shapes[$0].minX) < (shapes[$1].midY, shapes[$1].minX) }
        for (left, right) in zip(order, order.dropFirst())
        where abs(shapes[left].midY - shapes[right].midY) < 1 && shapes[right].minX - shapes[left].maxX < gap {
            let middle = (rects[left].maxX + rects[right].minX) / 2
            shapes[left].size.width = max(rects[left].width, middle - gap / 2 - shapes[left].minX)
            let maxX = shapes[right].maxX
            shapes[right].origin.x = min(rects[right].minX, middle + gap / 2)
            shapes[right].size.width = maxX - shapes[right].origin.x
        }
        return shapes
    }
}
#endif
