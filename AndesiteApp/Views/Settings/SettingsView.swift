import SwiftUI

enum EditorSettings {
    static let fontSizeKey = "editorFontSize"
    static let defaultFontSize: Double = 15
    static let fontNameKey = "editorFontName"
    /// Used when the name is empty or no installed font has it.
    static let defaultFontName = "SF Pro"
}

/// The Settings window (⌘,).
struct SettingsView: View {
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize
    @AppStorage(EditorSettings.fontNameKey) private var fontName = ""

    var body: some View {
        Form {
            Section("Appearance") {
                AccentSettingRow()
            }
            Section("Editor") {
                TextField("Font", text: $fontName, prompt: Text(EditorSettings.defaultFontName))
                Stepper(value: $fontSize, in: 10...28, step: 1) {
                    Text("Font size: \(Int(fontSize)) pt")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .appAccent()
    }
}
