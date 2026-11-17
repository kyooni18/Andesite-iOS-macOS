import SwiftUI
import AndesiteMarkdownUI

/// Picks how the editor's context menu lays out clipboard and format commands.
struct EditorMenuStyleSetting: View {
    @AppStorage(EditorMenuStyle.defaultsKey) private var style = EditorMenuStyle.flat

    var body: some View {
        Picker("Context Menu", selection: $style) {
            ForEach(EditorMenuStyle.allCases, id: \.self) { Text(Self.title($0)).tag($0) }
        }
    }

    private static func title(_ style: EditorMenuStyle) -> LocalizedStringKey {
        switch style {
        case .flat: "Flat list"
        case .iconRow: "Icon row"
        case .submenu: "Format submenu"
        }
    }
}
