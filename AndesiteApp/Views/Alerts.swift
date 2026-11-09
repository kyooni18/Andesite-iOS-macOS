import SwiftUI

extension View {
    /// Asks before an action would discard edits that could not be saved.
    func unsavedChangesAlert() -> some View { modifier(UnsavedChangesAlert()) }
    /// Presents the model's error message.
    func errorAlert() -> some View { modifier(ErrorAlert()) }
}

private struct UnsavedChangesAlert: ViewModifier {
    @Environment(VaultModel.self) private var model

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented) {
            Button("Try Again") { resolve(save: true) }
                .keyboardShortcut(.defaultAction)
            Button("Discard Changes", role: .destructive) { resolve(save: false) }
            Button("Cancel", role: .cancel) { resolve(save: nil) }
        } message: {
            Text("The file changed outside Andesite or could not be written. Your changes are lost if you discard them.")
        }
    }

    private var title: String {
        let titles = model.pendingDocumentTitles
        return titles.count == 1
            ? String(localized: "“\(titles[0])” could not be saved.")
            : String(localized: "\(titles.count) documents could not be saved.")
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { model.pendingAction != nil },
                set: { if !$0, model.pendingAction != nil { resolve(save: nil) } })
    }

    private func resolve(save: Bool?) {
        Task { await model.resolvePendingAction(save: save) }
    }
}

private struct ErrorAlert: ViewModifier {
    @Environment(VaultModel.self) private var model

    func body(content: Content) -> some View {
        content.alert("Andesite", isPresented: isPresented) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } })
    }
}
