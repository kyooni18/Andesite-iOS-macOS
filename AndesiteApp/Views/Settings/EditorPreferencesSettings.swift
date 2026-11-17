import SwiftUI
import AndesiteMarkdownUI

/// Editor layout and typing preferences, shared by the Mac and iOS settings.
struct EditorPreferencesSettings: View {
    @AppStorage(EditorPreferences.lineSpacingKey) private var lineSpacing = EditorPreferences.LineSpacing.standard
    @AppStorage(EditorPreferences.pageWidthKey) private var pageWidth = EditorPreferences.PageWidth.full
    @AppStorage(EditorPreferences.autoClosePairsKey) private var autoClosePairs = true
    @AppStorage(EditorPreferences.listShortcutsKey) private var listShortcuts = true
    @AppStorage(EditorPreferences.spellCheckKey) private var spellCheck = true

    var body: some View {
        Picker("Line Spacing", selection: $lineSpacing) {
            Text("Compact").tag(EditorPreferences.LineSpacing.compact)
            Text("Standard").tag(EditorPreferences.LineSpacing.standard)
            Text("Relaxed").tag(EditorPreferences.LineSpacing.relaxed)
        }
        Picker("Page Width", selection: $pageWidth) {
            Text("Full").tag(EditorPreferences.PageWidth.full)
            Text("Wide").tag(EditorPreferences.PageWidth.wide)
            Text("Medium").tag(EditorPreferences.PageWidth.medium)
            Text("Narrow").tag(EditorPreferences.PageWidth.narrow)
        }
        Toggle("Close Brackets Automatically", isOn: $autoClosePairs)
        Toggle("Continue Lists on Return", isOn: $listShortcuts)
        Toggle("Check Spelling", isOn: $spellCheck)
    }
}
