import SwiftUI

/// Asks for a name and creates an empty Markdown document.
struct NewDocumentSheet: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text("Untitled"))
        }
        .formStyle(.grouped)
        .navigationTitle("New Document")
        .frame(width: 340)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    let name = name
                    dismiss()
                    Task { await model.createDocument(named: name) }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
