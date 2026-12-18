import Foundation

/// What the extension screen selects and acts on, whichever tree it draws.
nonisolated extension ExtensionUI {
    struct Row: Identifiable, Sendable, Equatable {
        let id: String
        let actions: [Action]
    }

    enum RenderChange {
        case refresh, layout, newScreen
    }

    /// List and Grid items in section order; a Detail is one row; a Form or a MenuBar has none.
    var rows: [Row] {
        switch self {
        case .list(let list):
            list.sections.flatMap(\.items).map { Row(id: $0.id, actions: $0.actions) }
        case .grid(let grid):
            grid.sections.flatMap(\.items).map { Row(id: $0.id, actions: $0.actions) }
        case .detail(let detail):
            [Row(id: Self.detailRowID, actions: detail.actions)]
        case .form, .menuBar:
            []
        }
    }

    /// The main app filters a List or Grid itself unless this is true.
    var handlesSearch: Bool {
        switch self {
        case .list(let list): list.handlesSearch
        case .grid(let grid): grid.handlesSearch
        case .detail, .form, .menuBar: false
        }
    }

    var isCollection: Bool {
        switch self {
        case .list, .grid: true
        case .detail, .form, .menuBar: false
        }
    }

    var searchPlaceholder: String? {
        switch self {
        case .list(let list): list.searchPlaceholder
        case .grid(let grid): grid.searchPlaceholder
        case .detail, .form, .menuBar: nil
        }
    }

    var filter: Filter? {
        switch self {
        case .list(let list): list.filter
        case .grid(let grid): grid.filter
        case .detail, .form, .menuBar: nil
        }
    }

    var collectionControls: CollectionControls? {
        switch self {
        case .list(let list): list.controls
        case .grid(let grid): grid.controls
        case .detail, .form, .menuBar: nil
        }
    }

    var collectionEmptyState: EmptyState? {
        switch self {
        case .list(let list):
            list.emptyState.flatMap { list.sections.allSatisfy(\.items.isEmpty) ? $0 : nil }
        case .grid(let grid):
            grid.emptyState.flatMap { grid.sections.allSatisfy(\.items.isEmpty) ? $0 : nil }
        case .detail, .form, .menuBar:
            nil
        }
    }

    var isLoading: Bool {
        switch self {
        case .list(let list): list.isLoading
        case .grid(let grid): grid.isLoading
        case .detail(let detail): detail.isLoading
        case .form, .menuBar: false
        }
    }

    func renderChange(from previous: ExtensionUI) -> RenderChange {
        switch (self, previous) {
        case (.list, .list), (.grid, .grid), (.detail, .detail), (.form, .form), (.menuBar, .menuBar):
            return .refresh
        case (.list, .grid), (.grid, .list):
            let nextRows = rows
            guard !nextRows.isEmpty else { return .layout }
            let previousIDs = Set(previous.rows.lazy.map(\.id))
            return previousIDs.isEmpty || nextRows.contains { previousIDs.contains($0.id) }
                ? .layout : .newScreen
        default:
            return .newScreen
        }
    }

    /// The highlighted row's new index, or the same index once that row is gone.
    static func highlight(_ index: Int, from previous: [Row], to rows: [Row]) -> Int {
        let id = previous.indices.contains(index) ? previous[index].id : nil
        return restoredHighlight(id: id, index: index, in: rows)
    }

    static func restoredHighlight(id: String?, index: Int, in rows: [Row]) -> Int {
        if let id, let match = rows.firstIndex(where: { $0.id == id }) { return match }
        return min(max(index, 0), max(rows.count - 1, 0))
    }

    private static let detailRowID = "detail"
}

nonisolated extension ExtensionUI.Filter {
    var choices: [Option] { groups.flatMap(\.options) }
}

nonisolated extension Array where Element == ExtensionUI.Action {
    var hasMenuRows: Bool {
        contains {
            guard let group = $0.group, group.kind == .section else { return true }
            return $0.isEnabled && group.actions.hasMenuRows
        }
    }

    func firstLeaf(
        includingSubmenus: Bool = true, where matches: (Element) -> Bool
    ) -> Element? {
        for action in self {
            if let group = action.group {
                guard action.isEnabled, includingSubmenus || group.kind == .section else { continue }
                if let match = group.actions.firstLeaf(includingSubmenus: includingSubmenus, where: matches) {
                    return match
                }
            } else if matches(action) {
                return action
            }
        }
        return nil
    }
}

nonisolated extension ExtensionUI.Grid {
    /// Fewer than one column draws nothing, and past eight a cell is too small to read.
    var columnCount: Int { min(max(columns, 1), 8) }
}
