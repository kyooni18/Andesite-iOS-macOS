import Foundation

/// The editor's user-adjustable preferences (UserDefaults, so `@AppStorage`
/// in the apps' settings and the editor read the same values).
public enum EditorPreferences {
    public static let lineSpacingKey = "editorLineSpacing"
    public static let pageWidthKey = "editorPageWidth"
    public static let autoClosePairsKey = "editorAutoClosePairs"
    public static let listShortcutsKey = "editorListShortcuts"
    public static let spellCheckKey = "editorSpellCheck"

    public enum LineSpacing: String, CaseIterable, Sendable {
        case compact, standard, relaxed
        /// Extra points on top of the font's line height.
        var extra: CGFloat { switch self { case .compact: 0; case .standard: 2; case .relaxed: 6 } }
    }

    public enum PageWidth: String, CaseIterable, Sendable {
        case full, wide, medium, narrow
        var points: CGFloat? { switch self { case .full: nil; case .wide: 900; case .medium: 720; case .narrow: 600 } }
    }

    static var lineSpacing: LineSpacing {
        UserDefaults.standard.string(forKey: lineSpacingKey).flatMap(LineSpacing.init) ?? .standard
    }
    static var pageWidth: PageWidth {
        UserDefaults.standard.string(forKey: pageWidthKey).flatMap(PageWidth.init) ?? .full
    }
    static func flag(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
}
