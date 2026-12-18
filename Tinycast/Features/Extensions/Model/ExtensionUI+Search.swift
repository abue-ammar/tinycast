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
                var aliases: [SearchAlias] = []
                if let title = title(item) { aliases.append(.name(title)) }
                if let subtitle = subtitle(item) { aliases.append(.owner(subtitle)) }
                for keyword in keywords(item) ?? [] { aliases.append(.owner(keyword)) }
                guard let quality = SearchRelevance.quality(query, fields: SearchFields(aliases)) else {
                    return nil
                }
                return (item, quality, position)
            }
            .sorted { $0.quality != $1.quality ? $0.quality > $1.quality : $0.position < $1.position }
            .map(\.item)
    }
}

nonisolated private extension ExtensionUI.List {
    func filtered(by query: FuzzyMatch.Query) -> Self {
        var result = self
        result.sections = sections.compactMap { section -> Section? in
            var section = section
            section.items = ExtensionUI.matches(
                section.items, query, title: \.title, subtitle: \.subtitle, keywords: \.keywords)
            return section.items.isEmpty ? nil : section
        }
        result.emptyState = emptyState.flatMap { state in
            state.kind == .noMatches || sections.allSatisfy(\.items.isEmpty) ? state : nil
        }
        return result
    }
}

nonisolated private extension ExtensionUI.Grid {
    func filtered(by query: FuzzyMatch.Query) -> Self {
        var result = self
        result.sections = sections.compactMap { section -> Section? in
            var section = section
            section.items = ExtensionUI.matches(
                section.items, query, title: \.title, subtitle: \.subtitle, keywords: \.keywords)
            return section.items.isEmpty ? nil : section
        }
        result.emptyState = emptyState.flatMap { state in
            state.kind == .noMatches || sections.allSatisfy(\.items.isEmpty) ? state : nil
        }
        return result
    }
}
