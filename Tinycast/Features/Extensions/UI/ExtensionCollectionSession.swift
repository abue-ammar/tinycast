import Foundation

struct ExtensionCollectionSession {
    let template: ExtensionUI
    let queryGeneration: UInt64
    let firstRequest: ExtensionWire.PageRequest
    private(set) var ui: ExtensionUI
    private(set) var displayedGeneration: UUID?
    private(set) var pending: ExtensionWire.PageRequest?
    private(set) var pageCount = 0
    private var nextCursor: String?
    private var loadedCursors: Set<String> = []

    init(
        template: ExtensionUI, previous: Self?, query: String, filterID: String?,
        queryGeneration: UInt64
    ) {
        self.template = template
        self.queryGeneration = queryGeneration
        firstRequest = .init(query: query, filterID: filterID, generation: UUID())
        pending = firstRequest
        switch (template, previous?.ui) {
        case (.list, .list?), (.grid, .grid?):
            ui = previous?.ui ?? template
            displayedGeneration = previous?.displayedGeneration
        default:
            ui = template
        }
    }

    var nextPage: ExtensionWire.PageRequest? {
        nextCursor.map {
            .init(
                query: firstRequest.query, filterID: firstRequest.filterID,
                generation: firstRequest.generation, cursor: $0)
        }
    }

    func isInLastRow(_ item: String) -> Bool {
        switch ui {
        case .list(let list):
            return list.sections.last?.items.last?.id == item
        case .grid(let grid):
            guard let items = grid.sections.last?.items, !items.isEmpty else { return false }
            let count = (items.count - 1) % grid.columnCount + 1
            return items.suffix(count).contains { $0.id == item }
        case .detail, .form, .menuBar:
            return false
        }
    }

    mutating func begin(_ request: ExtensionWire.PageRequest) -> Bool {
        guard pending == nil, request == nextPage else { return false }
        pending = request
        return true
    }

    mutating func receive(_ reply: ExtensionWire.PageReply) {
        pending = nil
        nextCursor = nil
        let isFirst = reply.request.cursor == nil
        let base = isFirst ? template : ui
        guard let page = reply.page, let updated = joining(page.ui, to: base, replacing: isFirst) else {
            ui = base
            if isFirst { displayedGeneration = nil }
            return
        }
        ui = updated
        displayedGeneration = reply.request.generation
        pageCount += 1
        if let cursor = reply.request.cursor { loadedCursors.insert(cursor) }
        if let cursor = page.nextCursor, !loadedCursors.contains(cursor) { nextCursor = cursor }
    }

    private func joining(_ page: ExtensionUI, to previous: ExtensionUI, replacing: Bool) -> ExtensionUI? {
        switch (previous, page) {
        case (.list(let list), .list(let batch)):
            return .list(
                .init(
                    sections: append(batch.sections, to: replacing ? [] : list.sections, items: \.items) {
                        .init(title: $0.title, subtitle: $0.subtitle, items: $1)
                    }, handlesSearch: true, searchPlaceholder: list.searchPlaceholder, usesPagination: true,
                    filter: list.filter, emptyState: batch.emptyState ?? list.emptyState,
                    showsPreview: list.showsPreview))
        case (.grid(let grid), .grid(let batch)):
            return .grid(
                .init(
                    sections: append(batch.sections, to: replacing ? [] : grid.sections, items: \.items) {
                        .init(title: $0.title, items: $1)
                    }, columns: grid.columns, handlesSearch: true, searchPlaceholder: grid.searchPlaceholder,
                    usesPagination: true, filter: grid.filter, emptyState: batch.emptyState ?? grid.emptyState
                ))
        default:
            return nil
        }
    }

    private func append<Section, Item: Identifiable>(
        _ sections: [Section], to previous: [Section], items: KeyPath<Section, [Item]>,
        makeSection: (Section, [Item]) -> Section
    ) -> [Section] {
        var ids = Set(previous.lazy.flatMap { $0[keyPath: items] }.map(\.id))
        return previous
            + sections.compactMap { section in
                let newItems = section[keyPath: items].filter { ids.insert($0.id).inserted }
                return newItems.isEmpty ? nil : makeSection(section, newItems)
            }
    }
}
