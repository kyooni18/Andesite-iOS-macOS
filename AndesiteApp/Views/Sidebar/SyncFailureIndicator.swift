import SwiftUI

/// Shown in the vault bar only while the last sync failed; opens the Sync
/// settings, which explain the failure. Nothing is shown while sync works.
struct SyncFailureIndicator: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsView.tabKey) private var settingsTab = SettingsView.Tab.general

    var body: some View {
        if case .failed(_, let message) = model.sync.lastOutcome {
            Button {
                settingsTab = .sync
                openSettings()
            } label: {
                Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Couldn’t sync. \(message)")
            .accessibilityLabel("Sync failed")
            .accessibilityHint("Opens the Sync settings")
        }
    }
}
