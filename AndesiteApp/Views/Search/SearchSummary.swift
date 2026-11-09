import SwiftUI
import AndesiteCore

/// How search results are ordered.
enum SearchSort: String, CaseIterable, Identifiable {
    case nameAscending, nameDescending, mostMatches, path

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: String(localized: "File name (A to Z)")
        case .nameDescending: String(localized: "File name (Z to A)")
        case .mostMatches: String(localized: "Most matches")
        case .path: String(localized: "Path")
        }
    }

    func apply(_ results: [TextSearchResult]) -> [TextSearchResult] {
        let byName: (TextSearchResult, TextSearchResult) -> Bool = {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        switch self {
        case .nameAscending: return results.sorted(by: byName)
        case .nameDescending: return results.sorted { byName($1, $0) }
        case .mostMatches: return results.sorted { $0.matchCount != $1.matchCount ? $0.matchCount > $1.matchCount : byName($0, $1) }
        case .path: return results.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
    }
}

extension TextSearchResult {
    /// The file name without ".md".
    var displayName: String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    }
}

/// The result count and the sort order, under the search field.
struct SearchSummary: View {
    let count: Int
    @Binding var sort: SearchSort

    var body: some View {
        HStack(spacing: 8) {
            Text(count == 1 ? "1 result" : "\(count) results")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
            Spacer(minLength: 0)
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(SearchSort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(sort.title)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .medium))
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
}
