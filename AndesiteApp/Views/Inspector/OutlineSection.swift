import SwiftUI

/// The note's headings as an indented outline, from the text being edited.
/// Clicking one scrolls the editor to it; the heading at the top of the
/// editor is highlighted.
struct OutlineSection: View {
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    let document: OpenDocument

    var body: some View {
        let headings = inspector.analysis.headings
        InspectorSection("Outline", id: "outline", count: headings.isEmpty ? nil : headings.count) {
            if headings.isEmpty {
                InspectorPlaceholder("No headings")
            } else {
                let current = inspector.currentHeading?.line
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(headings) { heading in
                        InspectorRow(isSelected: heading.line == current) {
                            model.revealRequest = RevealRequest(documentID: document.id, line: heading.line)
                        } label: {
                            Text(heading.title.isEmpty ? String(localized: "Untitled heading") : heading.title)
                                .font(.system(size: 12.5, weight: heading.depth == 0 ? .medium : .regular))
                                .foregroundStyle(heading.line == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                .lineLimit(1)
                                .padding(.leading, CGFloat(heading.depth) * 12)
                        }
                        .help("Line \(heading.line)")
                    }
                }
            }
        }
    }
}
