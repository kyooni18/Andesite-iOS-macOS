import SwiftUI
import AndesiteCore
import UIKit
import AndesiteMarkdownUI

/// Light, dark, or following the system.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "ios.appearance"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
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
        if choice == .andesite { return AndesiteTone.uiColor }
        return UIColor(choice.color(custom: custom.color))
    }
}

/// Fonts offered for notes and code. Any other installed name is set with Custom.
enum EditorFonts {
    static let text = ["", "Georgia", "Palatino", "Avenir Next", "Charter", "Iowan Old Style", "Helvetica Neue", "Menlo"]
    static let code = ["", "Menlo", "Courier New"]
    /// The macOS defaults (EditorSettings); on iOS they mean the system font.
    static let macDefaults = [EditorSettings.defaultFontName, EditorSettings.defaultCodeFontName]

    static func title(_ name: String) -> String { name.isEmpty ? String(localized: "System") : name }

    /// The name to use on this device: a Mac default means the system font.
    static func resolved(_ name: String) -> String { macDefaults.contains(name) ? "" : name }

    /// True when a stored name is neither a preset nor a Mac default, so it
    /// was typed as a custom font (on the Mac or here).
    static func isCustom(_ name: String, presets: [String]) -> Bool {
        !name.isEmpty && !presets.contains(name) && !macDefaults.contains(name)
    }
}

/// Andesite's warm grey, readable as text and controls on iOS: the light
/// #CFC7BC on dark backgrounds, a deeper shade of it on light ones.
enum AndesiteTone {
    static let uiColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xCF / 255, green: 0xC7 / 255, blue: 0xBC / 255, alpha: 1)
            : UIColor(red: 0x7A / 255, green: 0x6E / 255, blue: 0x60 / 255, alpha: 1)
    }
    static let color = Color(uiColor: uiColor)
}

extension View {
    /// The accent from Settings, with Andesite's grey made legible.
    func iOSAccent() -> some View { modifier(IOSAccent()) }
}

private struct IOSAccent: ViewModifier {
    @AppStorage(AccentChoice.key) private var choice = AccentChoice.andesite
    @AppStorage(AccentChoice.customKey) private var custom = StoredColor(.gray)

    func body(content: Content) -> some View {
        let color = choice == .andesite ? AndesiteTone.color : choice.color(custom: custom.color)
        content.tint(color).environment(\.markdownAccentColor, color)
    }
}

/// A list row that is a button: the whole row is tappable, titles keep
/// the label colour (not the accent), and it dims while pressed.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}
