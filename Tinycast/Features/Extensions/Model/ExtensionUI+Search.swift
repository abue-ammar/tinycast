import Foundation

nonisolated extension ExtensionUI {
    /// Best match first within a section; a tree that handles search itself is left as it is.
    func filtered(by text: String) -> ExtensionUI {
        let query = FuzzyMatch.Query(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty, !handlesSearch else { return self }
        switch self {
        case .list(let list): return .list(list.filtered(by: query))
        case .grid(let grid): return .grid(grid.filtered(by: query))
        case .detail, .form, .menuBar: return self
        }
    }

    fileprivate static func matches<Item>(
        _ items: [Item], _ query: FuzzyMatch.Query, title: (Item) -> String?, subtitle: (Item) -> String?,
        keywords: (Item) -> [String]?
    ) -> [Item] {
        items.enumerated()
            .compactMap { position, item -> (item: Item, quality: Int, position: Int)? in
                var fields = SearchFields(
                    [title(item).map(SearchAlias.name), subtitle(item).map(SearchAlias.owner)]
                        .compactMap(\.self))
                for keyword in keywords(item) ?? [] { fields.append(.owner(keyword)) }
                guard let quality = SearchRelevance.quality(query, fields: fields) else { return nil }
                return (item, quality, position)
            }
            .sorted { $0.quality != $1.quality ? $0.quality > $1.quality : $0.position < $1.position }
            .map(\.item)
    }
}

nonisolated private extension ExtensionUI.List {
    func filtered(by query: FuzzyMatch.Query) -> Self {
        let sections = sections.compactMap { section -> Section? in
            let items = ExtensionUI.matches(
                section.items, query, title: \.title, subtitle: \.subtitle, keywords: \.keywords)
            return items.isEmpty
                ? nil : Section(title: section.title, subtitle: section.subtitle, items: items)
        }
        let emptyState = emptyState.flatMap { state in
            state.kind == .noMatches || self.sections.allSatisfy(\.items.isEmpty) ? state : nil
        }
        return Self(
            sections: sections, isLoading: isLoading, handlesSearch: handlesSearch,
            searchPlaceholder: searchPlaceholder, usesPagination: usesPagination, filter: filter,
            emptyState: emptyState, showsPreview: showsPreview, controls: controls)
    }
}

nonisolated private extension ExtensionUI.Grid {
    func filtered(by query: FuzzyMatch.Query) -> Self {
        let sections = sections.compactMap { section -> Section? in
            let items = ExtensionUI.matches(
                section.items, query, title: \.title, subtitle: \.subtitle, keywords: \.keywords)
            return items.isEmpty
                ? nil : Section(title: section.title, subtitle: section.subtitle, items: items)
        }
        let emptyState = emptyState.flatMap { state in
            state.kind == .noMatches || self.sections.allSatisfy(\.items.isEmpty) ? state : nil
        }
        return Self(
            sections: sections, columns: columns, isLoading: isLoading, handlesSearch: handlesSearch,
            searchPlaceholder: searchPlaceholder, usesPagination: usesPagination, filter: filter,
            emptyState: emptyState, controls: controls, layout: layout)
    }
}
