import SwiftUI

/// Shared tree content for the Mac sidebar and the iOS drawer.
struct DocumentTreeRows: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rows: [DocumentTreeRowInfo]
    let expanded: Set<String>
    let toggle: (String) -> Void
    #if os(macOS)
    let present: (SidebarSheet) -> Void
    #endif
    let collapseAll: () -> Void

    var body: some View {
        LazyVStack(spacing: 0) {
            #if os(macOS)
            if model.newItemDraft?.folder == "" {
                NewItemRow(depth: 0, continues: [], isLast: false)
            }
            #endif
            ForEach(rows) { row in
                item(row)
                    .transition(reduceMotion ? .opacity : .modifier(
                        active: TreeChildScale(scale: 0),
                        identity: TreeChildScale(scale: 1)
                    ).combined(with: .opacity))
                #if os(macOS)
                if let draft = model.newItemDraft, row.node.isFolder, row.id == draft.folder + "/" {
                    NewItemRow(depth: row.depth + 1,
                               continues: row.depth == 0 ? [] : row.continues + [!row.isLast],
                               isLast: row.node.children?.isEmpty ?? true)
                }
                #endif
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .easeInOut(duration: 0.22), value: expanded)
    }

    private func item(_ row: DocumentTreeRowInfo) -> some View {
        #if os(macOS)
        DocumentTreeItem(row: row, isExpanded: expanded.contains(row.id),
                         toggle: { toggle(row.id) }, present: present, collapseAll: collapseAll)
        #else
        DocumentTreeItem(row: row, isExpanded: expanded.contains(row.id),
                         toggle: { toggle(row.id) }, collapseAll: collapseAll)
        #endif
    }
}

private struct TreeChildScale: ViewModifier, Animatable {
    var scale: CGFloat

    var animatableData: CGFloat {
        get { scale }
        set { scale = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: 0.96 + 0.04 * scale, anchor: .top)
            .frame(height: DocumentTreeRow.height * scale, alignment: .top)
            .clipped()
    }
}
