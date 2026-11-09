import SwiftUI

/// A tag drawn as a capsule, matching how `#tags` look in the editor.
struct TagPill: View {
    let tag: String

    var body: some View {
        Text("#" + tag)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(.tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(.tint.opacity(0.14)))
    }
}
