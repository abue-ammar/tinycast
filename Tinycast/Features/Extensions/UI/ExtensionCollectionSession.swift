import Foundation

struct ExtensionCollectionSession {
    let template: ExtensionUI
    let queryGeneration: UInt64
    let firstRequest: ExtensionWire.PageRequest
    private(set) var keepsSelection: Bool
    private(set) var ui: ExtensionUI
    private(set) var displayedGeneration: UUID?
    private(set) var pending: ExtensionWire.PageRequest?
    private(set) var failedRequest: ExtensionWire.PageRequest?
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
        if let previous, template.renderChange(from: previous.ui) != .newScreen {
            ui = previous.ui
            displayedGeneration = previous.displayedGeneration
            keepsSelection =
                previous.queryGeneration == queryGeneration
                && (previous.displayedGeneration == previous.firstRequest.generation
                    || previous.keepsSelection)
        } else {
            ui = template
            keepsSelection = false
        }
    }

    var nextPage: ExtensionWire.PageRequest? {
        guard failedRequest == nil else { return nil }
        return nextCursor.map {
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

    mutating func retry(_ failed: ExtensionWire.PageRequest) -> ExtensionWire.PageRequest? {
        guard pending == nil, failedRequest == failed else { return nil }
        let request = ExtensionWire.PageRequest(
            query: failed.query, filterID: failed.filterID, generation: failed.generation,
            cursor: failed.cursor, retryID: UUID())
        failedRequest = nil
        pending = request
        return request
    }

    mutating func receive(_ reply: ExtensionWire.PageReply) -> Bool {
        guard pending == reply.request else { return false }
        pending = nil
        let isFirst = reply.request.cursor == nil
        let base = isFirst ? template : ui
        guard let page = reply.page, let updated = joining(page.ui, to: base, replacing: isFirst) else {
            failedRequest = reply.request
            if isFirst {
                ui = template
                displayedGeneration = nil
                keepsSelection = false
            }
            return false
        }
        ui = updated
        displayedGeneration = reply.request.generation
        pageCount += 1
        if let cursor = reply.request.cursor { loadedCursors.insert(cursor) }
        nextCursor = page.nextCursor.flatMap { loadedCursors.contains($0) ? nil : $0 }
        return true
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
                        .init(title: $0.title, subtitle: $0.subtitle, items: $1)
                    }, columns: grid.columns, handlesSearch: true, searchPlaceholder: grid.searchPlaceholder,
                    usesPagination: true, filter: grid.filter,
                    emptyState: batch.emptyState ?? grid.emptyState,
                    layout: grid.layout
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
