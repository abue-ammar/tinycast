import Foundation

/// Both Store windows search the signed catalog locally. Counts only affect an explicit popularity sort.
nonisolated struct ExtensionStoreSearch: Equatable {
    typealias Entry = ExtensionIndexFile.Entry

    struct Section: Identifiable {
        let id: String
        let title: String
        let entries: [Entry]
    }

    enum Order: CaseIterable, Hashable {
        case name, featured, popular, recentlyAdded, recentlyUpdated

        var symbol: String {
            switch self {
            case .name: "square.grid.2x2"
            case .featured: "star"
            case .popular: "chart.bar"
            case .recentlyAdded: "plus.circle"
            case .recentlyUpdated: "clock.arrow.circlepath"
            }
        }

        static func available(counts: [String: Int]) -> [Self] {
            allCases.filter { $0 != .popular || !counts.isEmpty }
        }

        var title: String {
            switch self {
            case .name: String(localized: "All Extensions")
            case .featured: String(localized: "Featured")
            case .recentlyAdded: String(localized: "Recently Added")
            case .recentlyUpdated: String(localized: "Recently Updated")
            case .popular: String(localized: "Most Popular")
            }
        }
    }

    var query = ""
    var category: String?
    var author: String?
    var order = Order.name

    static func categories(in index: ExtensionIndex) -> [String] {
        Set(index.listings.flatMap(\.categories)).sorted()
    }

    static func categoryTitle(_ id: String) -> String {
        id.replacingOccurrences(of: "-", with: " ").capitalized
    }

    static func authors(in index: ExtensionIndex) -> [ExtensionManifest.Author] {
        var seen = Set<String>()
        return index.listings.map(\.author).filter { seen.insert($0.github).inserted }
            .sorted { ($0.name, $0.github) < ($1.name, $1.github) }
    }

    static func matches(_ author: ExtensionManifest.Author, query: String) -> Bool {
        query.isEmpty || author.name.localizedStandardContains(query)
            || ("@" + author.github).localizedStandardContains(query)
    }

    var emptyTitle: String {
        if query.isEmpty, category == nil, author == nil {
            if order == .featured { return String(localized: "No Featured Extensions Yet") }
            if order == .recentlyUpdated { return String(localized: "No Recent Updates") }
        }
        return String(localized: "No Results")
    }

    func sections(in index: ExtensionIndex, counts: [String: Int]) -> [Section] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sort: Order = order == .popular && counts.isEmpty ? .name : order
        func matches(_ entry: Entry) -> Bool {
            if let category, !entry.categories.contains(category) { return false }
            if let author, entry.author.github != author { return false }
            if sort == .recentlyUpdated, entry.firstPublishedAt == entry.versionPublishedAt { return false }
            return text.isEmpty || entry.name.localizedStandardContains(text)
                || entry.description.localizedStandardContains(text)
                || Self.matches(entry.author, query: text)
                || matchedCommand(in: entry) != nil
        }

        var sections: [Section] = []
        var featured = Set<String>()
        if sort == .featured || (sort == .name && text.isEmpty && category == nil && author == nil) {
            let picks = index.file.featured.compactMap { id -> Entry? in
                guard featured.insert(id).inserted, let entry = index.listing(for: id), matches(entry)
                else { return nil }
                return entry
            }
            if !picks.isEmpty {
                sections.append(Section(id: "featured", title: Order.featured.title, entries: picks))
            }
            if sort == .featured { return sections }
        }

        let results = index.listings.filter { entry in
            !featured.contains(entry.id) && matches(entry)
        }.sorted { lhs, rhs in
            switch sort {
            case .name, .featured:
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .recentlyAdded:
                if lhs.firstPublishedAt != rhs.firstPublishedAt {
                    return lhs.firstPublishedAt > rhs.firstPublishedAt
                }
            case .recentlyUpdated:
                if lhs.versionPublishedAt != rhs.versionPublishedAt {
                    return lhs.versionPublishedAt > rhs.versionPublishedAt
                }
            case .popular:
                let left = counts[lhs.id, default: 0]
                let right = counts[rhs.id, default: 0]
                if left != right { return left > right }
            }
            return lhs.id < rhs.id
        }
        if !results.isEmpty {
            sections.append(Section(id: "results", title: sort.title, entries: results))
        }
        return sections
    }

    static func orderedCommands(
        _ source: [ExtensionManifest.Command], matching match: String?
    ) -> [ExtensionManifest.Command] {
        guard let match, let index = source.firstIndex(where: { $0.name == match }) else {
            return source
        }
        var commands = source
        commands.insert(commands.remove(at: index), at: 0)
        return commands
    }

    func matchedCommand(in entry: Entry) -> String? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !entry.name.localizedStandardContains(text) else { return nil }
        return entry.commands.first { command in
            command.title.localizedStandardContains(text) || command.name.localizedStandardContains(text)
                || command.subtitle?.localizedStandardContains(text) == true
                || command.keywords?.contains { $0.localizedStandardContains(text) } == true
        }?.name
    }
}
