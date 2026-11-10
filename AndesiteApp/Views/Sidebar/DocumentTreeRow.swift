import SwiftUI

/// One folder or document in the tree: depth guides, a chevron for folders,
/// and the name. No file icons.
struct DocumentTreeRow: View {
    #if os(iOS)
    static let height: CGFloat = 44
    /// The highlight behind the name: how far it reaches past the text, and its corners.
    private static let highlightOutset: CGFloat = 8
    private static let highlightRadius: CGFloat = 9
    #else
    static let height: CGFloat = 24
    private static let highlightOutset: CGFloat = 3
    private static let highlightRadius: CGFloat = 5
    #endif

    @Environment(VaultModel.self) private var model
    let row: DocumentTreeRowInfo
    let isExpanded: Bool
    var highlight: AnyShapeStyle = AnyShapeStyle(Color.clear)

    /// The vault-relative path, without a folder's trailing slash.
    private var path: String { row.node.isFolder ? String(row.id.dropLast()) : row.id }

    var body: some View {
        HStack(spacing: 0) {
            TreeGuides(depth: row.depth, continues: row.continues, isLast: row.isLast)
                .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                .frame(width: TreeGuides.width(depth: row.depth))
                .padding(.leading, 3)
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12)
                    .opacity(row.node.isFolder ? 1 : 0)
                    .padding(.trailing, 2)
                #if os(macOS)
                if model.renamingPath == path {
                    RenameField(path: path, original: row.node.name)
                } else {
                    name
                }
                #else
                name
                #endif
                Spacer()
            }
            // The highlight covers the name only, not the depth guides.
            .background(RoundedRectangle(cornerRadius: Self.highlightRadius, style: .continuous).fill(highlight)
                .padding(.vertical, -Self.highlightOutset).padding(.leading, 2))
            .padding(.leading, 1)
            .frame(maxHeight: .infinity)
        }
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .help(row.node.id)
    }

    private var name: some View {
        Text(row.node.name)
            #if os(iOS)
            .font(.body)
            #else
            .font(.system(size: 13))
            #endif
            .foregroundStyle(row.node.isOtherFile ? .secondary : .primary)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}
