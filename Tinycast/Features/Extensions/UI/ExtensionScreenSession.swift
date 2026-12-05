import Foundation

@MainActor
@Observable
final class ExtensionScreenSession {
    enum ScrollAnchor: Equatable {
        case item(String)
        case offset(CGFloat)
    }

    private struct Frame {
        let id: String?
        let query: String
        let filterID: String?
        let selectedID: String?
        let selection: Int
        let scroll: ScrollAnchor?
        let form: ExtensionFormSession?
        let pageCount: Int
    }

    private struct QueryReset {
        let action: UUID
        let generation: UInt64
    }

    let run: ExtensionSession
    private(set) var filterID: String?
    private(set) var form: ExtensionFormSession? {
        didSet { palette.showsExtensionForm = form != nil }
    }

    private let palette: PaletteState
    private var backStack: [Frame] = []
    private var collection: ExtensionCollectionSession?
    @ObservationIgnored private var narrowed: (query: String, ui: ExtensionUI)?
    @ObservationIgnored private var sentSearch: (text: String, filterID: String?)? = ("", nil)
    @ObservationIgnored private var actionQueryGeneration: UInt64?
    @ObservationIgnored private var queryReset: QueryReset?
    @ObservationIgnored private var returning: Frame?
    @ObservationIgnored private var scrollAnchor: ScrollAnchor?
    @ObservationIgnored private var restoredScroll: (anchor: ScrollAnchor, followToken: UUID)?

    init(run: ExtensionSession, palette: PaletteState) {
        self.run = run
        self.palette = palette
        run.isShown = true
        run.onUIChange = { [weak self] in self?.uiChanged(from: $0) }
        run.onPage = { [weak self] in self?.receivePage($0) }
        run.navigate = { [weak self] in self?.navigate(to: $0, replacing: $1) ?? false }
        run.clearQuery = { [weak self] in self?.clearQuery(for: $0) ?? false }
        uiChanged(from: nil)
    }

    var usesNavigation: Bool { run.screen != nil }
    var canGoBack: Bool { !backStack.isEmpty }

    var ui: ExtensionUI? {
        guard run.state != .gone else {
            let title = String(localized: "This command stopped.")
            let advice = String(localized: "Run it again to reopen it.")
            return .detail(ExtensionUI.Detail(markdown: "## \(title)\n\n\(advice)"))
        }
        return collection?.ui ?? run.ui
    }

    var isLoading: Bool {
        if let collection {
            return collection.queryGeneration != palette.queryGeneration || collection.pending != nil
        }
        return ui?.isLoading == true
    }

    var nextPage: ExtensionWire.PageRequest? {
        guard collection?.queryGeneration == palette.queryGeneration else { return nil }
        return collection?.nextPage
    }

    var filter: ExtensionUI.Filter? {
        guard run.state == .running, let filter = run.ui?.filter, !filter.options.isEmpty else { return nil }
        return filter
    }

    var emptyState: ExtensionUI.EmptyState? {
        guard !isLoading, nextPage == nil else { return nil }
        return ui(matching: palette.query)?.collectionEmptyState
    }

    func ui(matching query: String) -> ExtensionUI? {
        guard let ui else { return nil }
        if collection != nil { return ui }
        if let narrowed, narrowed.query == query { return narrowed.ui }
        let result = ui.filtered(by: query)
        narrowed = (query, result)
        return result
    }

    func pop() -> Bool {
        guard run.state == .running, let frame = backStack.popLast() else { return false }
        present(frame.id, returningTo: frame)
        return true
    }

    func close() {
        reset()
        run.onUIChange = nil
        run.onPage = nil
        run.navigate = nil
        run.clearQuery = nil
        run.stop(.closed)
        run.isShown = false
    }

    func queryChanged(to text: String) {
        guard palette.mode == .extensionCommand else { return }
        if let returning, returning.query != text { self.returning = nil }
        actionQueryGeneration = nil
        sendSearch(text)
    }

    func selectFilter(_ id: String) {
        guard palette.mode == .extensionCommand, id != filterID,
            filter?.options.contains(where: { $0.id == id }) == true
        else { return }
        filterID = id
        returning = nil
        queryReset = nil
        actionQueryGeneration = nil
        scrollAnchor = nil
        restoredScroll = nil
        palette.selection = 0
        palette.resetToken = UUID()
        sendSearch(palette.query)
    }

    func loadNextPage(_ request: ExtensionWire.PageRequest) {
        guard palette.mode == .extensionCommand, run.state == .running,
            request == nextPage, collection?.begin(request) == true
        else { return }
        run.send(.loadPage(request))
    }

    func select(_ row: String?) {
        guard run.ui != nil else { return }
        run.send(.select(item: row))
        if let row, let nextPage, collection?.isInLastRow(row) == true {
            loadNextPage(nextPage)
        }
    }

    func perform(_ action: String) {
        guard run.state == .running, let ui = run.ui else { return }
        actionQueryGeneration = palette.queryGeneration
        if let form {
            run.send(.submit(action: action, values: form.values))
        } else if ui.isCollection {
            sendSearch(palette.query)
            let token = UUID()
            queryReset = QueryReset(action: token, generation: palette.queryGeneration)
            run.send(.action(action), actionToken: token)
        } else {
            run.send(.action(action))
        }
    }

    func submitForm() {
        guard case .form(let tree)? = ui, let action = tree.actions.first else { return }
        perform(action.id)
    }

    func noteScroll(_ anchor: ScrollAnchor?, on token: UUID?) {
        guard token == run.screen?.token else { return }
        scrollAnchor = anchor
    }

    var scrollToRestore: ScrollAnchor? {
        guard restoredScroll?.followToken == palette.followToken else { return nil }
        return restoredScroll?.anchor
    }

    private func navigate(to id: String, replacing: Bool) -> Bool {
        guard palette.mode == .extensionCommand, (1...256).contains(id.utf8.count) else { return false }
        if !replacing {
            guard backStack.count < 15 else { return false }
            let rows = ui(matching: palette.query)?.rows ?? []
            let selection = ExtensionUI.restoredHighlight(id: nil, index: palette.selection, in: rows)
            backStack.append(
                Frame(
                    id: run.screen?.id, query: palette.query, filterID: filterID,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    selection: selection, scroll: scrollAnchor, form: form,
                    pageCount: collection?.pageCount ?? 0))
        }
        present(id)
        return true
    }

    private func present(_ id: String?, returningTo frame: Frame? = nil) {
        run.present(id)
        collection = nil
        form = nil
        narrowed = nil
        actionQueryGeneration = nil
        queryReset = nil
        sentSearch = nil
        returning = frame
        filterID = frame?.filterID
        scrollAnchor = nil
        restoredScroll = nil
        palette.query = frame?.query ?? ""
        palette.selection = 0
        palette.focusToken = UUID()
        palette.resetToken = UUID()
    }

    private func reset() {
        backStack.removeAll()
        collection = nil
        returning = nil
        filterID = nil
        form = nil
        narrowed = nil
        actionQueryGeneration = nil
        queryReset = nil
        scrollAnchor = nil
        restoredScroll = nil
    }

    private func uiChanged(from previous: ExtensionUI?) {
        guard run.state != .gone else {
            reset()
            palette.resetToken = UUID()
            return
        }
        narrowed = nil
        let options = filter?.options ?? []
        if !options.contains(where: { $0.id == filterID }), filterID != options.first?.id {
            filterID = options.first?.id
            queryReset = nil
            actionQueryGeneration = nil
        }
        let followsAction = actionQueryGeneration == palette.queryGeneration
        actionQueryGeneration = nil
        if palette.mode == .extensionCommand, let template = run.ui, template.usesPagination {
            form = nil
            startPageSearch(using: template)
            return
        }
        let previous = collection?.ui ?? previous
        collection = nil
        updateForm(afterAction: followsAction)
        guard palette.mode == .extensionCommand else { return }
        if let returning {
            restore(returning)
        } else if let previous {
            moveHighlight(from: previous, afterAction: followsAction)
        }
        sendSearch(palette.query)
    }

    private func updateForm(afterAction: Bool) {
        guard case .form(let tree)? = ui else { return form = nil }
        guard let draft = form ?? returning?.form else { return form = ExtensionFormSession(tree) }
        if afterAction { draft.reset(to: tree) } else { draft.update(to: tree) }
        if form == nil { form = draft }
    }

    private func restore(_ frame: Frame) {
        guard !isLoading, let ui = ui(matching: palette.query) else { return }
        returning = nil
        let rows = ui.rows
        palette.selection = ExtensionUI.restoredHighlight(
            id: frame.selectedID, index: frame.selection, in: rows)
        palette.preserveSelection()
        palette.followToken = UUID()
        if let anchor = frame.scroll {
            if case .item(let id) = anchor, !rows.contains(where: { $0.id == id }) { return }
            restoredScroll = (anchor, palette.followToken)
            scrollAnchor = anchor
        }
    }

    private func moveHighlight(from previous: ExtensionUI, afterAction: Bool) {
        guard let ui, let rows = self.ui(matching: palette.query)?.rows else { return }
        if !usesNavigation, ui.isAnotherScreen(than: previous) {
            queryReset = nil
            if afterAction { palette.query = "" }
            palette.selection = 0
            palette.resetToken = UUID()
            return
        }
        let previousRows = previous.filtered(by: palette.query).rows
        let index = ExtensionUI.restoredHighlight(id: nil, index: palette.selection, in: previousRows)
        // Search results start at the top.
        if ui.handlesSearch, index == 0 { return }
        let moved = ExtensionUI.highlight(index, from: previousRows, to: rows)
        guard moved != palette.selection else { return }
        palette.selection = moved
        palette.followToken = UUID()
    }

    private func sendSearch(_ text: String) {
        guard let template = run.ui, template.isCollection else { return }
        if template.usesPagination {
            if collection?.queryGeneration != palette.queryGeneration
                || collection?.firstRequest.filterID != filterID
            {
                startPageSearch(using: template)
            }
            return
        }
        let changedFilter = filterID != sentSearch?.filterID
        guard changedFilter || (template.handlesSearch && text != sentSearch?.text) else { return }
        sentSearch = (text, filterID)
        run.send(.search(text: text, filterID: filterID))
    }

    private func startPageSearch(using template: ExtensionUI) {
        guard run.state == .running else { return }
        let previous = collection?.firstRequest.filterID == filterID ? collection?.ui : nil
        let collection = ExtensionCollectionSession(
            template: template, previous: previous, query: palette.query, filterID: filterID,
            queryGeneration: palette.queryGeneration)
        self.collection = collection
        run.send(.loadPage(collection.firstRequest))
    }

    private func receivePage(_ reply: ExtensionWire.PageReply) {
        guard palette.mode == .extensionCommand, collection?.queryGeneration == palette.queryGeneration,
            collection?.pending == reply.request
        else { return }
        collection?.receive(reply)
        if let returning {
            if let nextPage, (collection?.pageCount ?? 0) < returning.pageCount {
                loadNextPage(nextPage)
            } else {
                restore(returning)
            }
        } else if reply.request.cursor == nil {
            palette.selection = 0
            palette.resetToken = UUID()
        }
    }

    private func clearQuery(for action: UUID) -> Bool {
        guard palette.mode == .extensionCommand, run.ui?.isCollection == true,
            let queryReset, queryReset.action == action, queryReset.generation == palette.queryGeneration,
            !palette.query.isEmpty
        else { return false }
        self.queryReset = nil
        actionQueryGeneration = nil
        palette.query = ""
        sendSearch("")
        return true
    }
}

private nonisolated extension ExtensionUI {
    var usesPagination: Bool {
        switch self {
        case .list(let list): list.usesPagination == true
        case .grid(let grid): grid.usesPagination == true
        case .detail, .form, .menuBar: false
        }
    }
}
