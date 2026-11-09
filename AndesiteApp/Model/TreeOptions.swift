import Foundation

/// How the sidebar tree orders and filters what it shows.
struct TreeOptions: Equatable {
    enum Sort: String, CaseIterable, Identifiable {
        case name, created, modified
        var id: String { rawValue }
        var label: String {
            switch self {
            case .name: String(localized: "Name")
            case .created: String(localized: "Date Created")
            case .modified: String(localized: "Date Edited")
            }
        }
    }

    var sort = Sort.name
    /// A–Z for names; newest first for dates.
    var reversed = false
    var foldersFirst = true
    /// Shows files that aren't notes (JSON, images, …) as well.
    var showsOtherFiles = false
}
