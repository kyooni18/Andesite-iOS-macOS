import Foundation

/// How the editor's right-click / edit menu lays out cut, copy, paste and formatting.
public enum EditorMenuStyle: String, CaseIterable, Sendable {
    /// Every command in one flat list (the default).
    case flat
    /// One row of icons for Cut, Copy, Paste and the text styles; the rest under Format.
    case iconRow
    /// The system actions, then a Format submenu.
    case submenu

    public static let defaultsKey = "editorMenuStyle"

    public static var current: EditorMenuStyle {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(EditorMenuStyle.init) ?? .flat
    }
}
