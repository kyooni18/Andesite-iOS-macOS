import SwiftUI

enum EditorSettings {
    static let fontSizeKey = "editorFontSize"
    static let defaultFontSize: Double = 15
}

/// The Settings window (⌘,).
struct SettingsView: View {
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize

    var body: some View {
        Form {
            Stepper(value: $fontSize, in: 10...28, step: 1) {
                Text("Editor font size: \(Int(fontSize)) pt")
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
    }
}
