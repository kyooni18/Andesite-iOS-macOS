import SwiftUI

/// The note's name, large, above its text. Editing it renames the file when
/// Return is pressed or the field loses focus; Escape puts the name back.
/// A new note's title takes focus with its text selected, ready to type over.
struct TitleField: View {
    @Environment(VaultModel.self) private var model
    let document: OpenDocument
    var isEditable = true
    @State private var title = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEditable {
                TextField("", text: $title, prompt: Text(VaultModel.untitledName))
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .bold))
                    .focused($isFocused)
                    .onSubmit(commit)
                    #if os(macOS)
                    .onExitCommand {
                        title = document.title
                        isFocused = false
                    }
                    #else
                    .submitLabel(.done)
                    #endif
                    .accessibilityLabel("Title")
            } else {
                Text(verbatim: document.title)
                    .font(.system(size: 26, weight: .bold))
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            title = document.title
            focusIfRequested()
        }
        .onChange(of: document.title) { title = document.title }
        .onChange(of: model.titleFocusRequest) { focusIfRequested() }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        .onChange(of: isEditable) { _, editable in if !editable { isFocused = false } }
    }

    private func focusIfRequested() {
        guard isEditable, model.titleFocusRequest == document.id else { return }
        model.titleFocusRequest = nil
        // Select the placeholder name so typing replaces it.
        #if os(macOS)
        DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        #else
        DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
        #endif
    }

    private func commit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != document.title else { return }
        guard !trimmed.isEmpty else { title = document.title; return }
        Task { await model.rename(document.id, to: trimmed) }
    }
}
