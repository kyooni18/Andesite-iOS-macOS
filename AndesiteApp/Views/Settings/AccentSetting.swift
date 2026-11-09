import SwiftUI
import AndesiteMarkdownUI

/// The app's accent colour, chosen in Settings. Andesite's own warm grey
/// (#CFC7BC, the asset catalog's AccentColor) by default.
enum AccentChoice: String, CaseIterable, Identifiable {
    case andesite, neutral, system, blue, purple, pink, red, orange, yellow, green, custom

    static let key = "accentColor"
    static let customKey = "accentCustomColor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .andesite: "Andesite"
        case .neutral: String(localized: "Neutral")
        case .system: String(localized: "System")
        case .custom: String(localized: "Custom")
        default: rawValue.capitalized
        }
    }

    /// The colour to tint with; `custom` uses the stored custom colour.
    func color(custom: Color) -> Color {
        switch self {
        case .andesite: Color("AccentColor")
        case .neutral: .gray
        case .system: .accentColor
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .custom: custom
        }
    }
}

/// A colour stored in UserDefaults as "r g b a" (sRGB).
struct StoredColor: RawRepresentable {
    var color: Color

    init(_ color: Color) { self.color = color }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ").compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        color = Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: parts[3])
    }

    var rawValue: String {
        let resolved = color.resolve(in: EnvironmentValues())
        return [resolved.red, resolved.green, resolved.blue, resolved.opacity]
            .map { String(Double($0)) }.joined(separator: " ")
    }
}

extension View {
    /// Tints the view with the accent colour chosen in Settings.
    func appAccent() -> some View { modifier(AppAccent()) }
}

private struct AppAccent: ViewModifier {
    @AppStorage(AccentChoice.key) private var choice = AccentChoice.andesite
    @AppStorage(AccentChoice.customKey) private var custom = StoredColor(.gray)

    func body(content: Content) -> some View {
        let color = choice.color(custom: custom.color)
        // The editor draws its own accents (tag pills) in AppKit.
        content.tint(color).environment(\.markdownAccentColor, color)
    }
}

/// The Settings controls for the accent colour.
struct AccentSettingRow: View {
    @AppStorage(AccentChoice.key) private var choice = AccentChoice.andesite
    @AppStorage(AccentChoice.customKey) private var custom = StoredColor(.gray)

    var body: some View {
        Picker("Accent colour", selection: $choice) {
            ForEach(AccentChoice.allCases) { option in
                Label {
                    Text(option.title)
                } icon: {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(option.color(custom: custom.color))
                }
                .tag(option)
            }
        }
        if choice == .custom {
            ColorPicker("Custom colour", selection: Binding(get: { custom.color },
                                                            set: { custom = StoredColor($0) }),
                        supportsOpacity: false)
        }
    }
}
