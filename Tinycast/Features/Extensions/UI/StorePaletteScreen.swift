import SwiftUI

/// Read listings and installs afresh on Back, keeping the user's chosen order and scroll anchor.
struct StorePaletteState: Equatable {
    var search = ExtensionStoreSearch()
    var ranking: [String: Int]?
    var id: String?
    var matchedCommand: String?
    var topID: String?
    var preview: Int?
    var tab = StoreDetailTab.overview

    static func selection(of id: String?, in ids: [String], fallback: Int) -> Int {
        if let id, let index = ids.firstIndex(of: id) { return index }
        return max(0, min(fallback, ids.count - 1))
    }
}

extension PaletteState {
    var canReturnToStore: Bool {
        mode == .extensionCommand && backStack.last?.mode.isStore == true
    }

    func openStoreListing(id: String, matchedCommand: String?) {
        guard mode == .extensionStore else { return }
        store.id = id
        store.matchedCommand = matchedCommand
        store.tab = matchedCommand == nil ? .overview : .commands
        store.topID = storeTopID
        push(mode: .storeDetails)
    }

    func showStorePreview(_ index: Int?) {
        guard mode == .storeDetails || mode == .storePreview else { return }
        if let index {
            if mode == .storeDetails { push(mode: .storePreview) }
            store.preview = index
        } else if mode == .storePreview {
            _ = pop()
        }
    }

    func moveStorePreview(by delta: Int, count: Int) {
        guard count > 0 else { return }
        let last = count - 1
        let index = store.preview.map { min(max($0 + delta, 0), last) } ?? (delta > 0 ? 0 : last)
        showStorePreview(index)
    }
}

@MainActor
struct StorePaletteFilter {
    let vm: PaletteState
    let index: ExtensionIndex?

    let counts: [String: Int]

    var isVisible: Bool { index != nil }

    var selection: Int {
        let items = menu.items
        if facet != nil { return items.lastIndex(where: \.isCurrent) ?? 0 }
        return items.firstIndex(where: \.isCurrent) ?? 0
    }

    private var facet: String? {
        if let author = vm.store.search.author { return "@\(author)" }
        return vm.store.search.category.map(ExtensionStoreSearch.categoryTitle)
    }

    var title: String {
        if let facet { return facet }
        return vm.store.search.order == .name
            ? String(localized: "All Categories") : vm.store.search.order.title
    }

    var badge: Int? { facet != nil && vm.store.search.order != .name ? 2 : nil }

    var orderItems: [PopoverMenuItem] {
        ExtensionStoreSearch.Order.available(counts: vm.store.ranking ?? counts).map { order in
            PopoverMenuItem(
                title: order.title, icon: .symbol(order.symbol), isCurrent: order == vm.store.search.order
            ) {
                vm.store.search.order = order
                vm.store.ranking = order == .popular ? counts : nil
                vm.resetToken = UUID()
            }
        }
    }

    var menu: PopoverMenuContent {
        guard let index else { return PopoverMenuContent(items: []) }
        let search = vm.store.search
        var items = orderItems
        items[0].sectionTitle = String(localized: "Browse")
        items.append(
            PopoverMenuItem(
                title: String(localized: "All Categories"), icon: .symbol("square.grid.2x2"),
                sectionTitle: String(localized: "Categories"), startsSection: true,
                isCurrent: facet == nil
            ) { select(nil) })
        for category in ExtensionStoreSearch.categories(in: index) {
            items.append(
                PopoverMenuItem(
                    title: ExtensionStoreSearch.categoryTitle(category), icon: .symbol("tag"),
                    isCurrent: category == search.category
                ) {
                    select(category)
                })
        }
        for (offset, author) in ExtensionStoreSearch.authors(in: index).enumerated() {
            items.append(
                PopoverMenuItem(
                    title: author.name, icon: .symbol("person"),
                    sectionTitle: offset == 0 ? String(localized: "Author") : nil,
                    startsSection: offset == 0, detail: "@\(author.github)",
                    isCurrent: author.github == search.author
                ) {
                    select(nil, author: author.github)
                })
        }
        return PopoverMenuContent(items: items)
    }

    private func select(_ category: String?, author: String? = nil) {
        vm.store.search.category = category
        vm.store.search.author = author
        vm.resetToken = UUID()
    }
}

struct StorePaletteScreen: PaletteScreen {
    static let commandsMenuID = "store-commands"
    let core: AppCore
    let openActions: () -> Void
    let search: ExtensionStoreSearch
    let sections: [ExtensionStoreSearch.Section]
    let rows: [ExtensionIndexFile.Entry]

    var vm: PaletteState { core.palette }
    var coordinator: ExtensionCoordinator { core.extensionCoordinator }
    var enabled: Bool { core.settings.extensionsEnabled }
    var isBrowsing: Bool { vm.mode == .extensionStore }
    var hidesSearchField: Bool { !isBrowsing }
    let actsWithoutRows = true

    init(core: AppCore, openActions: @escaping () -> Void) {
        self.core = core
        self.openActions = openActions
        let vm = core.palette
        var search = vm.store.search
        search.query = vm.query
        self.search = search
        if vm.mode == .extensionStore, core.settings.extensionsEnabled,
            let index = core.extensionCoordinator.catalog.index
        {
            sections = search.sections(
                in: index, counts: vm.store.ranking ?? core.extensionCoordinator.storeCounts)
        } else {
            sections = []
        }
        rows = sections.flatMap(\.entries)
    }

    var restoredSelection: Int? {
        vm.restoredSelection.map {
            StorePaletteState.selection(of: vm.store.id, in: rows.map(\.id), fallback: $0)
        }
    }

    func showDetails(_ entry: ExtensionIndexFile.Entry) {
        vm.openStoreListing(id: entry.id, matchedCommand: search.matchedCommand(in: entry))
    }

    func ownsVerticalKeys(at selection: Int) -> Bool { !isBrowsing }

    func move(_ delta: Int, axis: PaletteAxis, from selection: Int) -> Int? {
        guard axis == .horizontal, !isBrowsing, enabled, let id = vm.store.id,
            let entry = coordinator.catalog.index?.listing(for: id), !entry.screenshots.isEmpty
        else { return nil }
        vm.moveStorePreview(by: delta, count: entry.screenshots.count)
        return 0
    }

    func activate(at selection: Int) {
        guard let item = primary(at: selection), item.isSelectable else { return }
        item.action()
    }

    func tab(at selection: Int, backwards: Bool) -> Bool {
        guard vm.mode == .storeDetails, let id = vm.store.id,
            let entry = coordinator.catalog.index?.listing(for: id)
        else { return false }
        vm.store.tab = vm.store.tab.next(backwards: backwards, hasCommands: !entry.commands.isEmpty)
        return true
    }

    func secondary(at selection: Int) -> Bool { false }

    var primaryActionTitle: String {
        primary(at: vm.clampedSelection(rowCount: rows.count))?.title ?? ""
    }

    func hasPrimaryAction(at selection: Int) -> Bool { primary(at: selection) != nil }

    func hasActions(at selection: Int) -> Bool { enabled && vm.mode != .storePreview }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard enabled, vm.mode != .storePreview else { return false }
        switch shortcut {
        case .restart:
            coordinator.refreshStore()
        case .edit:
            guard let id = selectedID(at: selection), coordinator.storeListing(id: id).isInstalled else {
                return false
            }
            core.openExtensionSettings(ExtensionPage(id: id))
        default: return false
        }
        return true
    }

    func selectedID(at selection: Int) -> String? {
        if !isBrowsing { return vm.store.id }
        return rows.indices.contains(selection) ? rows[selection].id : nil
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let page = content(selection: selection, scroll: scroll)
        if isBrowsing { return AnyView(page) }
        return AnyView(page.modifier(StoreDetailFocus(token: vm.focusToken)))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        if !vm.isVisible {
            EmptyView()
        } else if !enabled {
            EmptyResults(text: String(localized: "Extensions are off"), systemImage: "puzzlepiece.extension")
        } else if isBrowsing {
            StorePaletteList(screen: self, selection: selection, scroll: scroll)
        } else if let id = vm.store.id {
            let listing = coordinator.storeListing(id: id)
            if let entry = listing.entry {
                detail(entry, listing: listing)
            } else {
                EmptyResults(text: listing.message ?? String(localized: "Extension unavailable"))
            }
        }
    }

    private func detail(_ entry: ExtensionIndexFile.Entry, listing: ExtensionStoreListing) -> some View {
        @Bindable var vm = vm
        let preview = Binding<Int?>(get: { vm.store.preview }, set: { vm.showStorePreview($0) })
        return ExtensionStoreDetail(
            entry: entry, listing: listing, count: coordinator.storeCounts[entry.id],
            matchedCommand: vm.store.matchedCommand, preview: preview, page: $vm.store.tab,
            overlaysPaletteBars: true
        ) {
            if listing.canCancel {
                StoreTransferButton(listing: listing) { coordinator.installer.cancel(entry.id) }
            }
        }
        .id(entry.id)
    }

}

/// With the search field hidden, keyboard events need a first responder inside the palette.
private struct StoreDetailFocus: ViewModifier {
    let token: UUID
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focusable()
            .focusEffectDisabled()
            .focused($focused)
            .task(id: token) {
                // Let the palette release the search editor before moving focus to the page.
                await Task.yield()
                if !Task.isCancelled { focused = true }
            }
    }
}
