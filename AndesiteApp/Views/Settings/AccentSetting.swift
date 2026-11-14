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
        #if os(macOS)
        let color = choice == .andesite ? AndesiteTone.color : choice.color(custom: custom.color)
        #else
        let color = choice.color(custom: custom.color)
        #endif
        // The editor draws its own accents (tag pills) in AppKit.
        content.tint(color).environment(\.markdownAccentColor, color)
    }
}

#if os(macOS)
/// Andesite's warm grey where it is text or a control (the current outline
/// heading, tag pills, the selection): #CFC7BC on dark backgrounds, a deeper
/// shade of it on light ones, where the light grey can't be read. The iOS
/// app has the same pair.
enum AndesiteTone {
    static let color = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xCF / 255, green: 0xC7 / 255, blue: 0xBC / 255, alpha: 1)
            : NSColor(srgbRed: 0x7A / 255, green: 0x6E / 255, blue: 0x60 / 255, alpha: 1)
    })
}
#endif

/// A colour dot as a plain image: menu pickers draw template symbols in one
/// colour, which made every choice look the same.
@MainActor
enum Swatch {
    static func image(for color: Color) -> Image {
        let renderer = ImageRenderer(content: Circle().fill(color).frame(width: 12, height: 12))
        renderer.scale = 3
        #if os(macOS)
        guard let image = renderer.nsImage else { return Image(systemName: "circle.fill") }
        image.isTemplate = false
        return Image(nsImage: image)
        #else
        guard let image = renderer.uiImage else { return Image(systemName: "circle.fill") }
        return Image(uiImage: image.withRenderingMode(.alwaysOriginal))
        #endif
    }
}

/// The Settings controls for the accent colour.
struct AccentSettingRow: View {
    private var andesiteColor: Color { AndesiteTone.color }

    @AppStorage(AccentChoice.key) private var choice = AccentChoice.andesite
    @AppStorage(AccentChoice.customKey) private var custom = StoredColor(.gray)

    var body: some View {
        Picker("Accent colour", selection: $choice) {
            ForEach(AccentChoice.allCases) { option in
                Label {
                    Text(option.title)
                } icon: {
                    Swatch.image(for: option == .andesite ? andesiteColor : option.color(custom: custom.color))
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
