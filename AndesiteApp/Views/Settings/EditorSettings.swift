import Foundation

/// Editor preferences shared by the macOS and iOS apps (UserDefaults keys).
enum EditorSettings {
    static let fontSizeKey = "editorFontSize"
    static let defaultFontSize: Double = 15
    static let fontNameKey = "editorFontName"
    /// Used when the name is empty or no installed font has it.
    static let defaultFontName = "SF Pro"
    /// Code blocks and inline code (used by the iOS editor).
    static let codeFontNameKey = "editorCodeFontName"
    static let defaultCodeFontName = "SF Mono"
}
