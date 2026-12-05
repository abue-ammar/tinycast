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
        let selectedID: String?
        let selection: Int
        let scroll: ScrollAnchor?
        let form: ExtensionFormSession?
    }

    private struct QueryReset {
        let action: UUID
        let generation: UInt64
    }

    let run: ExtensionSession
    private(set) var form: ExtensionFormSession? {
        didSet { palette.showsExtensionForm = form != nil }
    }

    private let palette: PaletteState
    private var backStack: [Frame] = []
    @ObservationIgnored private var narrowed: (query: String, ui: ExtensionUI)?
    @ObservationIgnored private var sentSearch: String? = ""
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
        return run.ui
    }

    func ui(matching query: String) -> ExtensionUI? {
        guard let ui else { return nil }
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
        run.navigate = nil
        run.clearQuery = nil
        run.stop(.closed)
        run.isShown = false
    }

    func queryChanged(to text: String) {
        if let returning, returning.query != text { self.returning = nil }
        actionQueryGeneration = nil
        sendSearch(text)
    }

    func select(_ row: String?) {
        guard run.ui != nil else { return }
        run.send(.select(item: row))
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
                    id: run.screen?.id, query: palette.query,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    selection: selection, scroll: scrollAnchor, form: form))
        }
        present(id)
        return true
    }

    private func present(_ id: String?, returningTo frame: Frame? = nil) {
        run.present(id)
        form = nil
        narrowed = nil
        actionQueryGeneration = nil
        queryReset = nil
        sentSearch = nil
        returning = frame
        scrollAnchor = nil
        restoredScroll = nil
        palette.query = frame?.query ?? ""
        palette.selection = 0
        palette.focusToken = UUID()
        palette.resetToken = UUID()
    }

    private func reset() {
        backStack.removeAll()
        returning = nil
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
        let followsAction = actionQueryGeneration == palette.queryGeneration
        actionQueryGeneration = nil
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
        guard let ui = ui(matching: palette.query), !ui.isLoading else { return }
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
        guard run.ui?.handlesSearch == true, text != sentSearch else { return }
        sentSearch = text
        run.send(.search(text: text))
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
