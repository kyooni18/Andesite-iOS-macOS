import SwiftUI

/// Appearance and editor preferences.
struct GeneralSettings: View {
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
                EditorMenuStyleSetting()
                EditorPreferencesSettings()
            }
        }
        .formStyle(.grouped)
    }
}
