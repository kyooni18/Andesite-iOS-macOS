import SwiftUI

/// One folder or document in the tree: depth guides, a chevron for folders,
/// and the name. No file icons.
struct DocumentTreeRow: View {
    static let height: CGFloat = 24

    let row: DocumentTreeRowInfo
    let isExpanded: Bool
    var highlight: AnyShapeStyle = AnyShapeStyle(Color.clear)

    var body: some View {
        HStack(spacing: 0) {
            TreeGuides(depth: row.depth, continues: row.continues, isLast: row.isLast)
                .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                .frame(width: TreeGuides.width(depth: row.depth))
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12)
                    .opacity(row.node.isFolder ? 1 : 0)
                Text(row.node.name)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(maxHeight: .infinity)
            // The highlight covers the name only, not the depth guides.
            .background(RoundedRectangle(cornerRadius: 5).fill(highlight))
        }
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .help(row.node.id)
    }
}
