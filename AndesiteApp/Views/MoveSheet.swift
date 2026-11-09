import SwiftUI

/// Moves or renames a document or folder by editing its vault-relative path.
struct MoveSheet: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let path: String
    @State private var destination: String

    init(path: String) {
        self.path = path
        _destination = State(initialValue: path)
    }

    var body: some View {
        Form {
            TextField("Path", text: $destination)
            Text("Links to it are updated.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .navigationTitle("Move “\(path)”")
        .frame(width: 380)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Move") {
                    let path = path, destination = destination
                    dismiss()
                    Task { await model.move(path, to: destination) }
                }
                .disabled(destination.trimmingCharacters(in: .whitespaces).isEmpty || destination == path)
            }
        }
    }
}
