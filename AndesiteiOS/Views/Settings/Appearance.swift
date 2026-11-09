import SwiftUI
import AndesiteCore
import UIKit

/// Light, dark, or following the system.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "ios.appearance"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    /// Applies the light/dark choice from Settings.
    func appAppearance() -> some View { modifier(AppAppearance()) }
}

private struct AppAppearance: ViewModifier {
    @AppStorage(AppearanceChoice.key) private var choice = AppearanceChoice.system

    func body(content: Content) -> some View {
        content.preferredColorScheme(choice.scheme)
    }
}

/// The accent colour from Settings, for UIKit views (the editor).
struct AccentUIColor {
    static func current() -> UIColor {
        let defaults = UserDefaults.standard
        let choice = defaults.string(forKey: AccentChoice.key).flatMap(AccentChoice.init) ?? .andesite
        let custom = defaults.string(forKey: AccentChoice.customKey).flatMap(StoredColor.init) ?? StoredColor(.gray)
        // Neutral grey is too faint for links in text; use the label colour's
        // secondary shade, which reads in both light and dark mode.
        if choice == .neutral { return .secondaryLabel }
        if choice == .system { return .systemBlue }
        if choice == .andesite { return UIColor(named: "AccentColor") ?? .secondaryLabel }
        return UIColor(choice.color(custom: custom.color))
    }
}

/// Fonts offered for notes and code (any installed font name also works).
enum EditorFonts {
    static let text = ["", "Georgia", "Palatino", "Avenir Next", "Charter", "Iowan Old Style", "Helvetica Neue", "Menlo"]
    static let code = ["", "Menlo", "Courier New"]

    static func title(_ name: String) -> String { name.isEmpty ? "System" : name }
}
