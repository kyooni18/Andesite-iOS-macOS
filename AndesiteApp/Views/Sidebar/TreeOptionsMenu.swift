import SwiftUI

/// The tree's sort and filter choices, remembered across launches.
struct TreeOptionsMenu: View {
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    var body: some View {
        Menu {
            Picker("Sort By", selection: $sort) {
                ForEach(TreeOptions.Sort.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Order", selection: $reversed) {
                Text(sort == .name ? "A to Z" : "Newest First").tag(false)
                Text(sort == .name ? "Z to A" : "Oldest First").tag(true)
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Folders on Top", isOn: $foldersFirst)
            Toggle("Show Other Files", isOn: $showsOtherFiles)
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(IconHoverFill())
        .help("Sort and Filter")
    }
}
