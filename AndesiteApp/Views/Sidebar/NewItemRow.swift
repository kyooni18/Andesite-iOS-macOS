import SwiftUI

/// The inline row for naming a new document or folder where it will appear.
/// Return creates it (".md" is added for documents); Escape or an empty
/// name cancels; clicking elsewhere creates it if it has a name.
struct NewItemRow: View {
    @Environment(VaultModel.self) private var model
    let depth: Int
    let continues: [Bool]
    let isLast: Bool
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            TreeGuides(depth: depth, continues: continues, isLast: isLast)
                .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                .frame(width: TreeGuides.width(depth: depth))
                .padding(.leading, 3)
            HStack(spacing: 0) {
                TextField("", text: $name, prompt: Text(model.newItemDraft?.kind == .folder ? "New folder" : "New document"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onExitCommand { model.newItemDraft = nil }
                    .padding(.leading, 3)
            }
            .frame(maxHeight: .infinity)
            .padding(.leading, 1)
            .padding(.vertical, 0)
        }
        .frame(height: DocumentTreeRow.height)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
    }

    private func commit() {
        guard model.newItemDraft != nil else { return }
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { model.newItemDraft = nil; return }
        Task { await model.commitNewItem(named: name) }
    }
}
