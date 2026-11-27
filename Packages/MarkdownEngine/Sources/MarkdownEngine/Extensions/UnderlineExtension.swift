//
//  UnderlineExtension.swift
//  MarkdownEngine
//
//  `<u>text</u>` underline as an inline span extension. Markdown has no
//  underline syntax, so the HTML tag pair is the portable choice: it is what
//  the HTML renderer emits anyway, and other Markdown tools read it the same.
//  Not registered by default; embedders opt in via:
//
//      configuration.extensions = [UnderlineExtension()]
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation

public struct UnderlineExtension: MarkdownExtension {

    /// Well-known id, referenced by the engine's formatting actions
    /// (context menu / Format commands).
    public static let identifier = "underline"

    public init() {}

    public var id: String { Self.identifier }

    public var inline: InlineSyntax? {
        InlineSyntax(open: "<u>", close: "</u>")
    }

    public func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] {
        [.underlineStyle: NSUnderlineStyle.single.rawValue]
    }

    public func html(childrenHTML: String) -> String {
        "<u>\(childrenHTML)</u>"
    }
}
