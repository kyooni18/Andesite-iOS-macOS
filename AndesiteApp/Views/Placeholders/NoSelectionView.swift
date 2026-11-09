import SwiftUI

/// Shown in the editor area when no document is selected.
struct NoSelectionView: View {
    var body: some View {
        ContentUnavailableView("No Document Selected", systemImage: "doc.text",
                               description: Text("Choose a document in the sidebar, or press ⌘N to create one."))
    }
}
