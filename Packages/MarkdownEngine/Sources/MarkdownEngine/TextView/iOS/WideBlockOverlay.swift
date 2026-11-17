#if os(iOS) || os(visionOS)
import UIKit

/// A horizontal scroller over a block image wider than the text column;
/// a tap puts the caret in the block (edit mode), as on the Mac.
final class WideBlockOverlay: UIScrollView, UIScrollViewDelegate {
    weak var ownerTextView: NativeTextView?
    var anchorTextLocation = 0
    var onScroll: ((CGFloat) -> Void)?
    private let imageView = UIImageView()

    init(ownerTextView: NativeTextView) {
        self.ownerTextView = ownerTextView
        super.init(frame: .zero)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = true
        alwaysBounceVertical = false
        isDirectionalLockEnabled = true
        backgroundColor = .clear
        imageView.contentMode = .topLeft
        imageView.isUserInteractionEnabled = true
        addSubview(imageView)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        imageView.addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setImage(_ image: UIImage) {
        guard imageView.image !== image else { return }
        imageView.image = image
        imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { onScroll?(contentOffset.x) }

    @objc private func tapped() {
        guard let textView = ownerTextView else { return }
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: min(anchorTextLocation, (textView.text as NSString).length), length: 0)
    }
}
#endif
