import SwiftUI

extension View {
    /// Asks whether to save before an action that would discard unsaved edits.
    func unsavedChangesAlert() -> some View { modifier(UnsavedChangesAlert()) }
    /// Presents the model's error message.
    func errorAlert() -> some View { modifier(ErrorAlert()) }
}

private struct UnsavedChangesAlert: ViewModifier {
    @Environment(VaultModel.self) private var model

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented) {
            Button("Save") { resolve(save: true) }
                .keyboardShortcut(.defaultAction)
            Button("Don't Save", role: .destructive) { resolve(save: false) }
            Button("Cancel", role: .cancel) { resolve(save: nil) }
        } message: {
            Text("Your changes will be lost if you don't save them.")
        }
    }

    private var title: String {
        "Do you want to save the changes you made to “\(model.openDocument?.title ?? "this document")”?"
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
