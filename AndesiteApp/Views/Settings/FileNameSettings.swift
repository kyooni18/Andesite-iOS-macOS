import SwiftUI

/// Whether names and note text are saved in composed Unicode (NFC), and a
/// way to convert the open vault's existing names and notes.
struct FileNameSettings: View {
    @Environment(VaultModel.self) private var model
    @AppStorage(VaultModel.normalizesNamesKey) private var normalizes = true
    @State private var isWorking = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle("Use composed (NFC) Unicode", isOn: $normalizes)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Normalize This Vault")
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isWorking { ProgressView().controlSize(.small) }
                Button("Normalize", action: normalize)
                    .disabled(model.vaultURL == nil || isWorking)
            }
        } header: {
            Text("Unicode")
        } footer: {
            Text("Some apps save text decomposed (NFD), so Korean or accented letters can look broken on other systems or fail to match in search. When this is on, file names and note text this app saves are composed. Normalizing rewrites the vault’s existing notes and names; each change stays in the note’s history.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var status: String {
        if let result { return result }
        guard model.vaultURL != nil else { return "Open a vault to check its names." }
        let count = model.decomposedNameCount
        return count == 0 ? "Names are composed. Normalizing also checks every note’s text."
                          : "\(count) \(count == 1 ? "name is" : "names are") decomposed. Normalizing also checks every note’s text."
    }

    private func normalize() {
        isWorking = true
        result = nil
        Task {
            let (notes, left) = await model.normalizeVault()
            isWorking = false
            let rewritten = notes == 0 ? "No note text needed changing" : "\(notes) \(notes == 1 ? "note" : "notes") rewritten"
            result = left == 0 ? "\(rewritten); every name is composed." : "\(rewritten); \(left) \(left == 1 ? "name" : "names") couldn’t be changed."
        }
    }
}
