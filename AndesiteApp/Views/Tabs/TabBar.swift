import SwiftUI

/// The tabs in the window's title-bar row, followed by a button that adds
/// an empty tab. Scrolls sideways when the tabs don't fit.
struct TabBar: View {
    static let height: CGFloat = 30

    @Environment(VaultModel.self) private var model

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                        TabItem(tab: tab, number: index + 1, isActive: tab.id == model.activeTabID)
                    }
                }
            }
            .fixedSize(horizontal: model.tabs.count < 4, vertical: false)
            Button(action: model.newTab) {
                Image(systemName: "plus")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("New Tab (⌘T)")
            Spacer(minLength: 0)
        }
        .frame(height: Self.height)
    }
}
