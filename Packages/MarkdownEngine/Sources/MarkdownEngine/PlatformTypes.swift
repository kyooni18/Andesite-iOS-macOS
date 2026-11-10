// The engine was written against AppKit. On iOS the shared code (parser,
// styling, layout and the editing logic in the coordinator) runs unchanged
// on top of UIKit through these names.
#if os(macOS)
import AppKit
#else
import UIKit

public typealias NSFont = UIFont
public typealias NSColor = UIColor
public typealias NSImage = UIImage
public typealias NSFontDescriptor = UIFontDescriptor
public typealias NSBezierPath = UIBezierPath
public typealias NSEdgeInsets = UIEdgeInsets
public typealias NSRect = CGRect
public typealias NSPoint = CGPoint
public typealias NSSize = CGSize
public typealias NSTextView = UITextView
public typealias NSTextViewDelegate = UITextViewDelegate
public typealias NSView = UIView

extension UIColor {
    public static var labelColor: UIColor { .label }
    public static var secondaryLabelColor: UIColor { .secondaryLabel }
    public static var tertiaryLabelColor: UIColor { .tertiaryLabel }
    public static var quaternaryLabelColor: UIColor { .quaternaryLabel }
    public static var linkColor: UIColor { .link }
    public static var textColor: UIColor { .label }
    public static var textBackgroundColor: UIColor { .systemBackground }
    public static var controlAccentColor: UIColor { .tintColor }
    public static var separatorColor: UIColor { .separator }
    public static var placeholderTextColor: UIColor { .placeholderText }
    public static var selectedTextBackgroundColor: UIColor { .tintColor.withAlphaComponent(0.25) }
    public static var unemphasizedSelectedTextBackgroundColor: UIColor { .systemFill }
    public static var gridColor: UIColor { .separator }
    public static var windowBackgroundColor: UIColor { .systemBackground }
    public static var underPageBackgroundColor: UIColor { .secondarySystemBackground }
    public static var controlBackgroundColor: UIColor { .secondarySystemBackground }

    public convenience init(calibratedWhite white: CGFloat, alpha: CGFloat) { self.init(white: white, alpha: alpha) }
    public convenience init(calibratedRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        self.init(red: r, green: g, blue: b, alpha: a)
    }
    public convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        self.init(red: r, green: g, blue: b, alpha: a)
    }
    public convenience init(name: String?, dynamicProvider: @escaping (UITraitCollection) -> UIColor) {
        self.init(dynamicProvider: dynamicProvider)
    }

    public var redComponent: CGFloat { rgba.0 }
    public var greenComponent: CGFloat { rgba.1 }
    public var blueComponent: CGFloat { rgba.2 }
    public var alphaComponent: CGFloat { rgba.3 }
    private var rgba: (CGFloat, CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }
    func usingColorSpace(_ space: Any) -> UIColor? { self }
    var cgColorValue: CGColor { cgColor }
}

/// AppKit's appearance, as UIKit's trait collection (light or dark).
public typealias NSAppearance = UITraitCollection
extension UITraitCollection {
    public struct Name: Hashable { public let rawValue: String }
    /// AppKit's appearance name: light or dark.
    public var name: Name { Name(rawValue: userInterfaceStyle == .dark ? "darkAqua" : "aqua") }
}

extension UIView {
    public var effectiveAppearance: UITraitCollection { traitCollection }
}

extension PlatformApplication {
    public var effectiveAppearance: UITraitCollection { UITraitCollection.current }
}

extension UIEdgeInsets {
    /// AppKit's `textContainerInset` is a size: horizontal and vertical.
    public var width: CGFloat { left }
    public var height: CGFloat { top }
}

extension UIFont {
    public convenience init?(descriptor: UIFontDescriptor?, size: CGFloat) {
        guard let descriptor else { return nil }
        self.init(descriptor: descriptor, size: size)
    }
}

extension UIImage {
    /// AppKit's drawn image. UIKit's context is already top-down, as a
    /// flipped AppKit image is.
    public convenience init(size: CGSize, flipped: Bool, drawingHandler: (CGRect) -> Bool) {
        let format = UIGraphicsImageRendererFormat.preferred()
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            _ = drawingHandler(CGRect(origin: .zero, size: size))
        }
        if let cg = image.cgImage {
            self.init(cgImage: cg, scale: image.scale, orientation: .up)
        } else {
            self.init()
        }
    }
}


/// The AppKit text-view surface the shared editing code is written against.
extension UITextView {
    @objc public var string: String {
        get { text ?? "" }
        set { text = newValue }
    }
    public func selectedRange() -> NSRange { selectedRange }
    public func setSelectedRange(_ range: NSRange) { selectedRange = range }
    public var selectedRanges: [NSValue] {
        get { [NSValue(range: selectedRange)] }
        set { if let first = newValue.first { selectedRange = first.rangeValue } }
    }
    /// AppKit's `shouldChangeText(in:replacementString:)`: asks the delegate
    /// and, as NSTextView does, records the change for undo (UIKit records
    /// only its own typing). The storage edit and `didChangeText()` follow.
    @discardableResult
    public func shouldChangeText(in range: NSRange, replacementString string: String?) -> Bool {
        let allowed = delegate?.textView?(self, shouldChangeTextIn: range, replacementText: string ?? "") ?? true
        if allowed, let string { registerUndo(replacing: range, with: string) }
        return allowed
    }

    private func registerUndo(replacing range: NSRange, with string: String) {
        guard let undoManager, undoManager.isUndoRegistrationEnabled else { return }
        let current = (text ?? "") as NSString
        guard NSMaxRange(range) <= current.length else { return }
        let old = current.substring(with: range)
        let changed = NSRange(location: range.location, length: (string as NSString).length)
        let selection = selectedRange
        undoManager.registerUndo(withTarget: self) { textView in
            textView.replayReplacement(changed, with: old, selection: selection)
        }
    }

    /// Undo (and redo) of a recorded change: straight to the storage, so
    /// the editor's typing handlers (list continuation…) don't act again.
    private func replayReplacement(_ range: NSRange, with string: String, selection: NSRange) {
        let length = textStorage.length
        guard NSMaxRange(range) <= length else { return }
        registerUndo(replacing: range, with: string)
        textStorage.replaceCharacters(in: range, with: string)
        didChangeText()
        let end = textStorage.length
        selectedRange = NSRange(location: min(selection.location, end), length: min(selection.length, end - min(selection.location, end)))
    }
    /// AppKit's `didChangeText()`: tells the delegate after a programmatic edit.
    public func didChangeText() {
        delegate?.textViewDidChange?(self)
    }
    /// AppKit's programmatic insertion: asks, edits, notifies, caret after.
    public func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        let range = replacementRange.location == NSNotFound ? selectedRange : replacementRange
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage.replaceCharacters(in: range, with: text)
        didChangeText()
        selectedRange = NSRange(location: range.location + (text as NSString).length, length: 0)
    }
    public func scrollRangeToVisible(_ range: NSRange, animated: Bool) { scrollRangeToVisible(range) }
    public var textContentStorage: NSTextContentStorage? {
        textLayoutManager?.textContentManager as? NSTextContentStorage
    }
    public var isRichText: Bool { get { allowsEditingTextAttributes } set { allowsEditingTextAttributes = newValue } }
    public var insertionPointColor: UIColor? { get { tintColor } set { tintColor = newValue } }
}

extension UITextView {
    public func hasMarkedText() -> Bool { markedTextRange != nil }
    public func markedRange() -> NSRange {
        guard let marked = markedTextRange else { return NSRange(location: NSNotFound, length: 0) }
        return NSRange(location: offset(from: beginningOfDocument, to: marked.start),
                       length: offset(from: marked.start, to: marked.end))
    }
    /// AppKit coalesces typing into one undo step until told to stop; UIKit's
    /// undo groups by run loop already.
    public func breakUndoCoalescing() {}
    public var enclosingScrollView: UIScrollView? { self }
}

extension NSTextContainer {
    /// AppKit's back-reference from a container to its text view.
    public var textView: UITextView? { MarkdownTextContainerRegistry.textView(for: self) }
    public var containerSize: CGSize { get { size } set { size = newValue } }
}

/// UIKit has no container → text view link; the editor registers its own.
@MainActor enum MarkdownTextContainerRegistry {
    private static let table = NSMapTable<NSTextContainer, UITextView>.weakToWeakObjects()
    nonisolated static func textView(for container: NSTextContainer) -> UITextView? {
        MainActor.assumeIsolated { table.object(forKey: container) }
    }
    static func register(_ textView: UITextView) { table.setObject(textView, forKey: textView.textContainer) }
}

extension UIBezierPath {
    public func appendRect(_ rect: CGRect) { append(UIBezierPath(rect: rect)) }
    public func line(to point: CGPoint) { addLine(to: point) }
}

extension NSAttributedString {
    public func boundingRect(with size: CGSize, options: NSStringDrawingOptions) -> CGRect {
        boundingRect(with: size, options: options, context: nil)
    }
}

extension UITraitCollection {
    public func performAsCurrentDrawingAppearance(_ body: () -> Void) { performAsCurrent(body) }
}

extension NSAttributedString.Key {
    /// AppKit's spelling-state attribute; no effect on iOS.
    public static let spellingState = NSAttributedString.Key("NSSpellingState")
}

extension NSValue {
    public convenience init(rect: CGRect) { self.init(cgRect: rect) }
    public var rectValue: CGRect { cgRectValue }
}
public enum NSColorSpace { case sRGB, deviceRGB, genericRGB }
extension UIColor {
    public func usingColorSpace(_ space: NSColorSpace) -> UIColor? { self }
}

extension UITextView {
    public var textContainerOrigin: CGPoint { CGPoint(x: textContainerInset.left, y: textContainerInset.top) }
    /// NSText's raw replacement: the storage only, no undo, no delegate.
    public func replaceCharacters(in range: NSRange, with string: String) {
        textStorage.replaceCharacters(in: range, with: string)
    }
    public var isContinuousSpellCheckingEnabled: Bool {
        get { spellCheckingType != .no }
        set { spellCheckingType = newValue ? .default : .no }
    }
    public var isAutomaticSpellingCorrectionEnabled: Bool {
        get { autocorrectionType != .no }
        set { autocorrectionType = newValue ? .default : .no }
    }
    public var isGrammarCheckingEnabled: Bool { get { false } set {} }
    /// The embedder owns smart quotes on iOS (Andesite keeps them off, as
    /// Markdown wants straight quotes); the engine's toggling is ignored.
    public var isAutomaticQuoteSubstitutionEnabled: Bool {
        get { smartQuotesType != .no }
        set {}
    }
}

/// AppKit's "what kind of event is being handled": the editing logic asks it
/// to tell typing from clicks. The iOS text view records its last input.
public enum PlatformEventType { case keyDown, keyUp, leftMouseDown, leftMouseUp, leftMouseDragged, periodic, flagsChanged }
public struct PlatformEvent {
    public let type: PlatformEventType
    public var locationInWindow: CGPoint = .zero
}
public struct PlatformApplication: Sendable {
    @MainActor public var currentEvent: PlatformEvent? {
        PlatformInput.last.map { PlatformEvent(type: $0, locationInWindow: PlatformInput.location) }
    }
}
public let NSApp = PlatformApplication()
@MainActor enum PlatformInput {
    static var last: PlatformEventType?
    static var location: CGPoint = .zero
}
extension UIFontDescriptor.SymbolicTraits {
    public static var bold: Self { .traitBold }
    public static var italic: Self { .traitItalic }
    public static var monoSpace: Self { .traitMonoSpace }
}

extension UIImage {
    public convenience init?(systemSymbolName name: String, accessibilityDescription: String?) {
        self.init(systemName: name)
    }
}
extension UIImage {
    public func withSymbolConfiguration(_ configuration: UIImage.SymbolConfiguration) -> UIImage? {
        applyingSymbolConfiguration(configuration)
    }
}

extension UIView {
    public var visibleRect: CGRect { bounds }
    public func setNeedsDisplay(_ rect: CGRect) { setNeedsDisplay() }
}
extension UITextView {
    public var isAutomaticDashSubstitutionEnabled: Bool {
        get { smartDashesType != .no }
        set { smartDashesType = newValue ? .default : .no }
    }
    public var isAutomaticTextReplacementEnabled: Bool { get { true } set {} }
    public var isAutomaticTextCompletionEnabled: Bool { get { true } set {} }
    public var isAutomaticLinkDetectionEnabled: Bool { get { false } set {} }
    public var isAutomaticDataDetectionEnabled: Bool { get { false } set {} }
    public var smartInsertDeleteEnabled: Bool {
        get { smartInsertDeleteType != .no }
        set { smartInsertDeleteType = newValue ? .default : .no }
    }
    public var allowsUndo: Bool { get { true } set {} }
    public var needsDisplay: Bool { get { false } set { if newValue { setNeedsDisplay() } } }
    public func setSelectedRange(_ range: NSRange, affinity: UITextStorageDirection, stillSelecting: Bool) {
        selectedRange = range
    }
}
#endif

/// Optional on both platforms, as AppKit's are.
extension NSTextView {
    public var mdTextStorage: NSTextStorage? { textStorage }
    public var mdTextContainer: NSTextContainer? { textContainer }
}
