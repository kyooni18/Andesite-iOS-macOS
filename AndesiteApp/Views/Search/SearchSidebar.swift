import SwiftUI
import AndesiteCore

/// Searches note contents as you type: a search field, a results summary
/// with sorting, then results grouped by note with highlighted lines.
struct SearchSidebar: View {
    @Environment(VaultModel.self) private var model
    @AppStorage("searchSort") private var sort: SearchSort = .nameAscending
    @State private var results: [TextSearchResult] = []
    @State private var isSearching = false
    @State private var collapsed: Set<Data> = []

    var body: some View {
        if let tag = model.tagFilter {
            TaggedNotesList(tag: tag)
        } else {
            textSearch
        }
    }

    private var textSearch: some View {
        VStack(spacing: 0) {
            SearchField(query: Bindable(model.sidebar).searchQuery,
                        caseSensitive: Bindable(model.sidebar).searchCaseSensitive,
                        allCollapsed: !results.isEmpty && collapsed.count == results.count,
                        setAllCollapsed: { collapsed = $0 ? Set(results.map(\.entryID)) : [] })
            if !trimmedQuery.isEmpty {
                SearchSummary(count: results.count, query: trimmedQuery, sort: $sort)
            }
            ActivityLine(isActive: isSearching)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(sorted) { result in
                        SearchResultGroup(result: result, query: trimmedQuery,
                                          isCollapsed: collapsed.contains(result.entryID),
                                          toggle: { toggle(result.entryID) })
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.visible)
            .overlay { emptyMessage }
        }
        .disabled(model.vaultURL == nil)
        .task(id: SearchRequest(query: trimmedQuery, caseSensitive: caseSensitive)) { await search() }
    }

    /// The search is remembered per vault, across launches.
    private var query: String { model.sidebar.searchQuery }
    private var caseSensitive: Bool { model.sidebar.searchCaseSensitive }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
    private var sorted: [TextSearchResult] { sort.apply(results) }

    private func search() async {
        guard !trimmedQuery.isEmpty else {
            results = []
            isSearching = false
            return
        }
        // Wait for a pause in typing before scanning.
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            results = try await model.searchText(trimmedQuery, caseSensitive: caseSensitive)
            collapsed = collapsed.intersection(results.map(\.entryID))
        } catch is CancellationError {
        } catch {
            results = []
        }
    }

    private func toggle(_ id: Data) {
        if collapsed.remove(id) == nil { collapsed.insert(id) }
    }

    @ViewBuilder private var emptyMessage: some View {
        if results.isEmpty, !trimmedQuery.isEmpty, !isSearching {
            Text("No results")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// What a search depends on; a change restarts it.
private struct SearchRequest: Equatable {
    let query: String
    let caseSensitive: Bool
}

extension TextSearchResult: @retroactive Identifiable {
    public var id: Data { entryID }
}
