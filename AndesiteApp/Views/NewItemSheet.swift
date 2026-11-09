import SwiftUI

/// What the New sheet creates.
enum NewItemKind: String, Identifiable {
    case document, folder
    var id: String { rawValue }
}

/// Asks for a name and creates an empty document or folder in `folder`.
struct NewItemSheet: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: NewItemKind
    /// Vault-relative folder to create in; "" for the root.
    let folder: String
    @State private var name = ""

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text(kind == .document ? "Untitled" : "New Folder"))
            if !folder.isEmpty {
                LabeledContent("In", value: folder)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(kind == .document ? "New Document" : "New Folder")
        .frame(width: 340)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", action: create)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func create() {
        let name = name, folder = folder, kind = kind
        dismiss()
        Task {
            switch kind {
            case .document: await model.createDocument(named: name, in: folder)
            case .folder: await model.createFolder(named: name, in: folder)
            }
        }
    }
}
