import SwiftUI

/// Edits a tree row's name in place. Return renames, Escape cancels, and
/// clicking elsewhere renames too. The name starts selected.
struct RenameField: View {
    @Environment(VaultModel.self) private var model
    let path: String
    let original: String
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $name)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 1))
            .focused($isFocused)
            .onSubmit(commit)
            .onExitCommand { model.renamingPath = nil }
            .onAppear {
                name = original
                isFocused = true
                DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
            }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
    }

    private func commit() {
        guard model.renamingPath == path else { return }
        model.renamingPath = nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != original else { return }
        Task { await model.rename(path, to: name) }
    }
}
