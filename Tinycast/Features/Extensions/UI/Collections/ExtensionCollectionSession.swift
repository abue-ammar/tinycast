import Foundation

struct ExtensionCollectionSession {
    private static let maximumPages = 32

    let template: ExtensionUI
    let queryGeneration: UInt64
    let firstRequest: ExtensionWire.PageRequest
    private(set) var keepsSelection: Bool
    private var loadedUI: ExtensionUI
    private var refresh: (ui: ExtensionUI, pageCount: Int)?
    private(set) var displayedGeneration: UUID?
    private(set) var pending: ExtensionWire.PageRequest?
    private(set) var failedRequest: ExtensionWire.PageRequest?
    private(set) var pageCount = 0
    private(set) var reachedLimit = false
    private var remainingBytes = ExtensionWire.maximumFrameBytes
    private var itemIDs: Set<String> = []
    private var nextCursor: String?
    private var loadedCursors: Set<String> = []

    init(
        template: ExtensionUI, previous: Self?, query: String, filterID: String?,
        queryGeneration: UInt64, afterAction: Bool = false
    ) {
        self.template = template
        self.queryGeneration = queryGeneration
        firstRequest = .init(query: query, filterID: filterID, generation: UUID())
        pending = firstRequest
        if let previous, template.renderChange(from: previous.ui) != .newScreen {
            loadedUI = previous.ui
            displayedGeneration = previous.displayedGeneration
            keepsSelection =
                previous.queryGeneration == queryGeneration
                && (previous.displayedGeneration == previous.firstRequest.generation
                    || previous.keepsSelection)
            if keepsSelection {
                refresh = previous.refresh
                if refresh == nil, afterAction, previous.pageCount > 1 {
                    refresh = (previous.ui, previous.pageCount)
                }
            }
        } else {
            loadedUI = template
            keepsSelection = false
        }
    }

    var ui: ExtensionUI { refresh?.ui ?? loadedUI }
    var isRestoringPages: Bool { refresh != nil }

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

    mutating func retry(_ failed: ExtensionWire.PageRequest) -> ExtensionWire.PageRequest? {
        guard pending == nil, failedRequest == failed else { return nil }
        let request = ExtensionWire.PageRequest(
            query: failed.query, filterID: failed.filterID, generation: failed.generation,
            cursor: failed.cursor, retryID: UUID())
        failedRequest = nil
        pending = request
        return request
    }

    mutating func receive(_ reply: ExtensionWire.PageReply, payloadBytes: Int) -> Bool {
        guard pending == reply.request else { return false }
        pending = nil
        nextCursor = nil
        defer {
            if nextCursor == nil || pageCount >= (refresh?.pageCount ?? 0) {
                refresh = nil
                if pageCount > 0 { displayedGeneration = reply.request.generation }
            }
        }
        if reply.page != nil, payloadBytes > remainingBytes {
            reachedLimit = true
            return true
        }
        let isFirst = reply.request.cursor == nil
        let previousCount = itemIDs.count
        let base = isFirst ? template : loadedUI
        guard let page = reply.page, let updated = joining(page.ui, to: base, replacing: isFirst) else {
            failedRequest = reply.request
            if isFirst {
                loadedUI = template
                displayedGeneration = nil
                keepsSelection = false
            }
            return false
        }
        loadedUI = updated
        pageCount += 1
        remainingBytes -= payloadBytes
        if let cursor = reply.request.cursor { loadedCursors.insert(cursor) }
        guard itemIDs.count > previousCount, let next = page.nextCursor, !loadedCursors.contains(next)
        else { return true }
        reachedLimit = pageCount == Self.maximumPages || remainingBytes == 0
        if !reachedLimit { nextCursor = next }
        return true
    }

    private mutating func joining(
        _ page: ExtensionUI, to previous: ExtensionUI, replacing: Bool
    ) -> ExtensionUI? {
        switch (previous, page) {
        case (.list(var list), .list(let batch)):
            list.sections = append(
                batch.sections, to: replacing ? [] : list.sections, items: \.items,
                heading: { ($0.title, $0.subtitle) })
            list.isLoading = false
            list.handlesSearch = true
            list.usesPagination = true
            list.emptyState = batch.emptyState ?? list.emptyState
            list.controls = nil
            return .list(list)
        case (.grid(var grid), .grid(let batch)):
            grid.sections = append(
                batch.sections, to: replacing ? [] : grid.sections, items: \.items,
                heading: { ($0.title, $0.subtitle) })
            grid.isLoading = false
            grid.handlesSearch = true
            grid.usesPagination = true
            grid.emptyState = batch.emptyState ?? grid.emptyState
            grid.controls = nil
            return .grid(grid)
        default:
            return nil
        }
    }

    private mutating func append<Section, Item: Identifiable>(
        _ sections: [Section], to previous: [Section], items: WritableKeyPath<Section, [Item]>,
        heading: (Section) -> (title: String?, subtitle: String?)
    ) -> [Section] where Item.ID == String {
        let incoming = sections.compactMap { section -> Section? in
            let uniqueItems = section[keyPath: items].filter { itemIDs.insert($0.id).inserted }
            guard !uniqueItems.isEmpty else { return nil }
            var section = section
            section[keyPath: items] = uniqueItems
            return section
        }

        guard let lastIndex = previous.indices.last, let first = incoming.first else {
            return previous + incoming
        }
        let lastHeading = heading(previous[lastIndex])
        guard lastHeading.title != nil || lastHeading.subtitle != nil, lastHeading == heading(first) else {
            return previous + incoming
        }

        var joined = previous
        joined[lastIndex][keyPath: items].append(contentsOf: first[keyPath: items])
        joined.append(contentsOf: incoming.dropFirst())
        return joined
    }
}
