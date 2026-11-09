import SwiftUI

/// Back and forward through the active tab's history (⌘[ and ⌘]).
struct HistoryButtons: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            PlainIconButton(systemImage: "chevron.left", help: "Back (⌘[)") { model.goBack() }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.4)
            PlainIconButton(systemImage: "chevron.right", help: "Forward (⌘])") { model.goForward() }
                .disabled(!model.canGoForward)
                .opacity(model.canGoForward ? 1 : 0.4)
        }
    }
}
