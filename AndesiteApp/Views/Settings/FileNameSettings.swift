import SwiftUI

/// Whether file and folder names are saved in composed Unicode (NFC), and
/// a way to convert the open vault's existing names.
struct FileNameSettings: View {
    @Environment(VaultModel.self) private var model
    @AppStorage(VaultModel.normalizesNamesKey) private var normalizes = true
    @State private var isWorking = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle("Use composed (NFC) names", isOn: $normalizes)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Normalize Existing Names")
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isWorking { ProgressView().controlSize(.small) }
                Button("Normalize", action: normalize)
                    .disabled(model.vaultURL == nil || model.decomposedNameCount == 0 || isWorking)
            }
        } header: {
            Text("File Names")
        } footer: {
            Text("Some apps save names decomposed (NFD), so Korean or accented names can look broken on other systems. Names this app creates or renames are composed when this is on.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var status: String {
        if let result { return result }
        guard model.vaultURL != nil else { return "Open a vault to check its names." }
        let count = model.decomposedNameCount
        return count == 0 ? "Every name in “\(model.vaultName ?? "")” is composed."
                          : "\(count) \(count == 1 ? "name" : "names") in “\(model.vaultName ?? "")” \(count == 1 ? "is" : "are") decomposed."
    }

    private func normalize() {
        isWorking = true
        result = nil
        Task {
            let left = await model.normalizeNamesInVault()
            isWorking = false
            result = left == 0 ? "Done. Every name is composed now." : "\(left) \(left == 1 ? "name" : "names") couldn’t be changed."
        }
    }
}
