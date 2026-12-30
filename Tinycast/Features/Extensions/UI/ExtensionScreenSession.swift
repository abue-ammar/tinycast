import Foundation

@MainActor
@Observable
final class ExtensionScreenSession {
    struct Actions: Equatable {
        struct Target {
            let action: ExtensionUI.Action
            let preview: ExtensionWire.PreviewRequest?
        }

        var rowID: String?
        var row: [ExtensionUI.Action] = []
        var preview: [ExtensionUI.Action] = []
        var request: ExtensionWire.PreviewRequest?

        var hasMenuRows: Bool { row.hasMenuRows || preview.hasMenuRows }

        var primary: Target? { target(includingSubmenus: false) { _ in true } }

        func matching(_ shortcuts: [ExtensionActionShortcut]) -> Target? {
            for shortcut in shortcuts {
                let match = target(includingSubmenus: true) {
                    $0.isEnabled && $0.shortcut.flatMap(ExtensionActionShortcut.init) == shortcut
                }
                if let match { return match }
            }
            return nil
        }

        private func target(
            includingSubmenus: Bool, where matches: (ExtensionUI.Action) -> Bool
        ) -> Target? {
            if let action = row.firstLeaf(includingSubmenus: includingSubmenus, where: matches) {
                return Target(action: action, preview: nil)
            }
            guard let action = preview.firstLeaf(includingSubmenus: includingSubmenus, where: matches) else {
                return nil
            }
            return Target(action: action, preview: request)
        }
    }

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

    private struct ScreenAction {
        let id = UUID()
        let queryGeneration: UInt64
        var awaitsRender = true
    }

    private struct PreviewLoad {
        let request: ExtensionWire.PreviewRequest
        let queryGeneration: UInt64
        var reply: ExtensionWire.PreviewReply?
    }

    let run: ExtensionSession
    private(set) var filterID: String?
    private(set) var form: ExtensionFormSession? {
        didSet { palette.showsExtensionForm = form != nil }
    }

    private let palette: PaletteState
    private let files: ExtensionFileAccess?
    private let allowsFileAccess: Bool
    private let quickLook: ExtensionQuickLookSession?
    private var backStack: [Frame] = []
    private var collection: ExtensionCollectionSession?
    private var previewLoad: PreviewLoad?
    @ObservationIgnored private var requestedPageSelection: (id: String, generation: UInt64)?
    @ObservationIgnored private var narrowed: (query: String, ui: ExtensionUI)?
    @ObservationIgnored private var sentSearch: (text: String, filterID: String?)? = ("", nil)
    @ObservationIgnored private var currentAction: ScreenAction?
    @ObservationIgnored private var returning: Frame?
    @ObservationIgnored private var scrollAnchor: ScrollAnchor?
    @ObservationIgnored private var restoredScroll: (anchor: ScrollAnchor, followToken: UUID)?
    @ObservationIgnored private var formPicker:
        (
            fieldID: String, kind: ExtensionUI.Form.Picker,
            task: Task<Void, Never>
        )?

    init(
        run: ExtensionSession, palette: PaletteState, files: ExtensionFileAccess? = nil,
        allowsFileAccess: Bool = false, quickLook: ExtensionQuickLookSession? = nil
    ) {
        self.run = run
        self.palette = palette
        self.files = files
        self.allowsFileAccess = allowsFileAccess
        self.quickLook = quickLook
        run.isShown = true
        run.onUIChange = { [weak self] in self?.uiChanged(from: $0) }
        run.onPage = { [weak self] in self?.receivePage($0, payloadBytes: $1) }
        run.onPreview = { [weak self] in self?.receivePreview($0) }
        run.onFormSubmission = { [weak self] in self?.form?.completeSubmission($0) }
        run.navigate = { [weak self] in self?.navigate(to: $0, replacing: $1) ?? false }
        run.popScreen = { [weak self] in self?.pop() ?? false }
        run.clearQuery = { [weak self] in self?.clearQuery(for: $0) ?? false }
        uiChanged(from: nil)
    }

    isolated deinit {
        formPicker?.task.cancel()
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

    var reachedPageLimit: Bool {
        collection?.queryGeneration == palette.queryGeneration && collection?.reachedLimit == true
    }

    var selectionGeneration: UUID? {
        collection?.displayedGeneration ?? collection?.failedRequest?.generation
    }

    var failedPage: ExtensionWire.PageRequest? {
        guard collection?.queryGeneration == palette.queryGeneration else { return nil }
        return collection?.failedRequest
    }

    var isRetryingPage: Bool {
        collection?.queryGeneration == palette.queryGeneration && collection?.pending?.retryID != nil
    }

    var filter: ExtensionUI.Filter? {
        guard run.state == .running, let filter = run.ui?.filter, !filter.choices.isEmpty else { return nil }
        return filter
    }

    var emptyState: ExtensionUI.EmptyState? {
        guard !isLoading, nextPage == nil, failedPage == nil else { return nil }
        return ui(matching: palette.query)?.collectionEmptyState
    }

    var preview: ExtensionWire.PreviewReply? {
        guard let previewLoad, isCurrentPreview(previewLoad) else { return nil }
        return previewLoad.reply
    }

    var isLoadingPreview: Bool {
        guard let previewLoad, previewLoad.reply == nil else { return false }
        return isCurrentPreview(previewLoad)
    }

    var failedPreview: ExtensionWire.PreviewRequest? {
        guard let preview, preview.failed == true else { return nil }
        return preview.request
    }

    var quickLookTarget: ExtensionQuickLookSession.Target? {
        guard allowsFileAccess, quickLook != nil, palette.isVisible, palette.mode == .extensionCommand,
            run.state == .running
        else { return nil }
        if case .detail(let detail)? = ui, let file = detail.quickLook {
            return .init(file: file, screenToken: run.screen?.token, previewID: nil)
        }
        if let preview, let file = preview.detail?.quickLook {
            return .init(file: file, screenToken: run.screen?.token, previewID: preview.request.id)
        }
        return nil
    }

    func showQuickLook(_ target: ExtensionQuickLookSession.Target) {
        guard target == quickLookTarget else { return }
        quickLook?.toggle(target) { [weak self] in self?.quickLookTarget == target }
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
        run.onPreview = nil
        run.onFormSubmission = nil
        run.navigate = nil
        run.popScreen = nil
        run.clearQuery = nil
        run.returnToLauncher = nil
        run.stop(.closed)
        run.isShown = false
    }

    func paletteDidHide() {
        currentAction = nil
    }

    func ownsAction(_ action: UUID) -> Bool {
        guard palette.isVisible, palette.mode == .extensionCommand else { return false }
        if let form { return form.isCurrentSubmission(action) }
        return isCurrentAction(action)
    }

    func queryChanged(to text: String) {
        guard palette.mode == .extensionCommand else { return }
        if let returning, returning.query != text { self.returning = nil }
        currentAction?.awaitsRender = false
        sendSearch(text)
        updatePreview()
    }

    func selectFilter(_ id: String) {
        guard palette.mode == .extensionCommand, id != filterID,
            filter?.choices.contains(where: { $0.id == id }) == true
        else { return }
        filterID = id
        returning = nil
        requestedPageSelection = nil
        currentAction = nil
        scrollAnchor = nil
        restoredScroll = nil
        palette.selection = 0
        palette.preserveSelection()
        palette.resetToken = UUID()
        retirePreview()
        sendSearch(palette.query)
        updatePreview()
    }

    func loadNextPage(_ request: ExtensionWire.PageRequest) {
        guard palette.mode == .extensionCommand, run.state == .running,
            request == nextPage, collection?.begin(request) == true
        else { return }
        run.send(.loadPage(request))
    }

    func retryPage(_ failed: ExtensionWire.PageRequest) {
        guard palette.mode == .extensionCommand, run.state == .running,
            failed == failedPage, let request = collection?.retry(failed)
        else { return }
        run.send(.loadPage(request), retainedPageGeneration: collection?.displayedGeneration)
    }

    func retryPreview(_ failed: ExtensionWire.PreviewRequest) {
        guard failed == failedPreview else { return }
        loadPreview(for: failed.itemID)
    }

    func select(_ row: String?) {
        guard run.ui != nil else { return }
        run.send(.select(item: row), retainedPageGeneration: selectionGeneration)
        updatePreview()
        if let row, let nextPage, collection?.isInLastRow(row) == true {
            loadNextPage(nextPage)
        }
    }

    private var canUsePageActions: Bool {
        guard let collection else { return true }
        guard collection.queryGeneration == palette.queryGeneration else { return false }
        return collection.pageCount == 0 ? collection.keepsSelection : !collection.isRestoringPages
    }

    func actions(at selection: Int) -> Actions {
        guard canUsePageActions else { return Actions() }
        if case .form(let form)? = ui { return Actions(row: form.actions) }
        if let action = emptyState?.action { return Actions(row: [action]) }
        let rows = ui(matching: palette.query)?.rows ?? []
        let selection = min(max(selection, 0), max(rows.count - 1, 0))
        guard rows.indices.contains(selection) else { return Actions() }
        let row = rows[selection]
        guard let preview, preview.request.itemID == row.id,
            let actions = preview.detail?.actions, !actions.isEmpty
        else { return Actions(rowID: row.id, row: row.actions) }
        return Actions(rowID: row.id, row: row.actions, preview: actions, request: preview.request)
    }

    func target(for shortcuts: [ExtensionActionShortcut]) -> Actions.Target? {
        guard !shortcuts.isEmpty, run.state == .running, form?.isSubmitting != true else { return nil }
        return actions(at: palette.selection).matching(shortcuts)
    }

    func perform(_ target: Actions.Target) {
        guard target.action.isEnabled else { return }
        perform(target.action.id, fromPreview: target.preview)
    }

    func perform(_ action: String, fromPreview request: ExtensionWire.PreviewRequest? = nil) {
        guard run.state == .running, canUsePageActions, let ui = run.ui else { return }
        if let form, case .form(let tree) = ui {
            guard request == nil, tree.actions.firstLeaf(where: { $0.id == action && $0.isEnabled }) != nil,
                let id = form.beginSubmission()
            else { return }
            run.send(.submit(action: action, values: form.values), actionToken: id)
            return
        }
        let input: ExtensionWire.Input
        if let request {
            guard let preview, preview.request == request,
                preview.detail?.actions.firstLeaf(where: { $0.id == action && $0.isEnabled }) != nil
            else { return }
            input = .previewAction(action: action, request: request)
        } else {
            input = .action(action)
        }
        if ui.isCollection { sendSearch(palette.query) }
        let source = ScreenAction(queryGeneration: palette.queryGeneration)
        currentAction = source
        run.send(input, actionToken: source.id)
    }

    func submitForm() {
        guard form != nil, let target = actions(at: palette.selection).primary else { return }
        perform(target)
    }

    var hasForegroundInteraction: Bool { formPicker != nil || run.hasForegroundReply }

    func canChoose(_ kind: ExtensionUI.Form.Picker) -> Bool {
        files != nil && (kind == .application || allowsFileAccess)
    }

    func choose(_ kind: ExtensionUI.Form.Picker, for fieldID: String) {
        guard run.state == .running, palette.isVisible, formPicker == nil, canChoose(kind), let files,
            let form, form.fields.contains(where: { $0.id == fieldID && $0.kind == .picker(kind) })
        else { return }
        form.focusedField = fieldID
        let task = Task { [weak self] in
            defer {
                if !Task.isCancelled, let self {
                    formPicker = nil
                    if palette.isVisible { palette.focusToken = UUID() }
                }
            }
            do {
                guard let selection = try await files.chooseFormValue(kind),
                    !Task.isCancelled, let self, self.form === form, run.state == .running, palette.isVisible
                else { return }
                form.setPickedValue(selection.value, title: selection.title, for: fieldID)
            } catch {
                if !Task.isCancelled, let self, palette.isVisible { run.onActionFailure?() }
            }
        }
        formPicker = (fieldID, kind, task)
    }

    private func cancelFormPicker() {
        formPicker?.task.cancel()
        formPicker = nil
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
        form?.cancelSubmission()
        cancelFormPicker()
        quickLook?.close()
        run.present(id)
        collection = nil
        previewLoad = nil
        requestedPageSelection = nil
        form = nil
        narrowed = nil
        currentAction = nil
        sentSearch = nil
        returning = frame
        filterID = frame?.filterID
        scrollAnchor = nil
        restoredScroll = nil
        if let frame, !frame.query.isEmpty {
            palette.rewriteQuery(frame.query)
        } else {
            palette.query = ""
        }
        palette.selection = 0
        palette.focusToken = UUID()
        palette.resetToken = UUID()
    }

    private func reset() {
        cancelFormPicker()
        quickLook?.close()
        backStack.removeAll()
        collection = nil
        previewLoad = nil
        requestedPageSelection = nil
        returning = nil
        filterID = nil
        form = nil
        narrowed = nil
        currentAction = nil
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
        let controls = run.ui?.collectionControls
        let options = filter?.choices ?? []
        let preferredID = filterID ?? returning?.filterID ?? controls?.initialFilterID
        let resolvedID = options.first { $0.id == preferredID }?.id ?? options.first?.id
        if filterID != resolvedID {
            filterID = resolvedID
            currentAction = nil
        }
        let priorControls = previous?.collectionControls
        let selectedID =
            returning == nil && controls?.selectedItemID != priorControls?.selectedItemID
            ? controls?.selectedItemID : nil
        if palette.mode == .extensionCommand, returning == nil,
            let text = controls?.searchText, text != priorControls?.searchText
        {
            let query = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            if query != palette.query { palette.rewriteQuery(query) }
        }
        let followsAction =
            currentAction?.awaitsRender == true
            && currentAction?.queryGeneration == palette.queryGeneration
        currentAction?.awaitsRender = false
        if palette.mode == .extensionCommand, let template = run.ui, template.usesPagination {
            if let previous = collection?.ui ?? previous, template.renderChange(from: previous) == .newScreen
            {
                currentAction = nil
            }
            cancelFormPicker()
            form = nil
            if let selectedID {
                requestedPageSelection = (selectedID, palette.queryGeneration)
            } else if controls?.selectedItemID != priorControls?.selectedItemID {
                requestedPageSelection = nil
            }
            let pageTemplate = template.pageTemplate
            if collection?.template != pageTemplate || controls == priorControls {
                startPageSearch(using: pageTemplate, afterAction: followsAction)
            } else {
                sendSearch(palette.query)
                if collection?.pageCount ?? 0 > 0, let selectedID {
                    requestedPageSelection = nil
                    highlight(selectedID)
                    updatePreview()
                }
            }
            return
        }
        let previous = collection?.ui ?? previous
        collection = nil
        requestedPageSelection = nil
        updateForm()
        guard palette.mode == .extensionCommand else { return }
        if let returning {
            restore(returning)
        } else if let previous {
            moveHighlight(from: previous, afterAction: followsAction)
        }
        if let selectedID { highlight(selectedID) }
        sendSearch(palette.query)
        updatePreview()
    }

    private func updateForm() {
        guard case .form(let tree)? = ui else {
            cancelFormPicker()
            form = nil
            return
        }
        if let picker = formPicker,
            !tree.fields.contains(where: { $0.id == picker.fieldID && $0.kind == .picker(picker.kind) })
        {
            cancelFormPicker()
        }
        guard let draft = form ?? returning?.form else {
            let canPickFiles = canChoose(.file)
            form = ExtensionFormSession(tree, allowsFileAccess: canPickFiles) { [weak self] source, input in
                guard let self, form === source, palette.isVisible else { return }
                run.send(input)
            }
            return
        }
        draft.update(to: tree, restoring: form == nil)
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
        let change = ui.renderChange(from: previous)
        if change == .newScreen { currentAction = nil }
        if !usesNavigation, change == .newScreen {
            if afterAction { palette.query = "" }
            palette.selection = 0
            palette.preserveSelection()
            palette.resetToken = UUID()
            return
        }
        let previousRows = previous.filtered(by: palette.query).rows
        let index = ExtensionUI.restoredHighlight(id: nil, index: palette.selection, in: previousRows)
        if change != .layout, ui.handlesSearch, index == 0, !ui.showsPreview { return }
        let moved = ExtensionUI.highlight(index, from: previousRows, to: rows)
        guard change == .layout || moved != palette.selection else { return }
        palette.selection = moved
        palette.followToken = UUID()
    }

    @discardableResult
    private func highlight(_ id: String) -> Bool {
        guard let index = ui(matching: palette.query)?.rows.firstIndex(where: { $0.id == id }) else {
            return false
        }
        palette.selection = index
        palette.preserveSelection()
        palette.followToken = UUID()
        return true
    }

    private func sendSearch(_ text: String) {
        guard let template = run.ui, template.isCollection else { return }
        if template.usesPagination {
            if collection?.queryGeneration != palette.queryGeneration
                || collection?.firstRequest.filterID != filterID
            {
                startPageSearch(using: template.pageTemplate)
            }
            return
        }
        let changedFilter = filterID != sentSearch?.filterID
        guard changedFilter || (template.handlesSearch && text != sentSearch?.text) else { return }
        sentSearch = (text, filterID)
        run.send(.search(text: text, filterID: filterID))
    }

    private func startPageSearch(using template: ExtensionUI, afterAction: Bool = false) {
        guard run.state == .running else { return }
        let previous = collection?.firstRequest.filterID == filterID ? collection : nil
        retirePreview()
        let collection = ExtensionCollectionSession(
            template: template, previous: previous, query: palette.query, filterID: filterID,
            queryGeneration: palette.queryGeneration, afterAction: afterAction)
        self.collection = collection
        run.send(.loadPage(collection.firstRequest), retainedPageGeneration: collection.displayedGeneration)
    }

    private func receivePage(_ reply: ExtensionWire.PageReply, payloadBytes: Int) {
        guard palette.mode == .extensionCommand, collection?.queryGeneration == palette.queryGeneration else {
            return
        }
        guard collection?.pending == reply.request else { return }
        let previous = collection?.keepsSelection == true ? collection?.ui : nil
        let restoringPages = collection?.isRestoringPages == true
        let received = collection?.receive(reply, payloadBytes: payloadBytes) == true
        guard received || (restoringPages && reply.request.cursor != nil) else { return }
        if collection?.isRestoringPages == true, let nextPage {
            loadNextPage(nextPage)
            return
        }
        if let returning {
            if let nextPage, (collection?.pageCount ?? 0) < returning.pageCount {
                loadNextPage(nextPage)
            } else {
                restore(returning)
            }
        } else if reply.request.cursor == nil || restoringPages {
            let selectedID = requestedPageSelection.flatMap { selection in
                selection.generation == palette.queryGeneration ? selection.id : nil
            }
            requestedPageSelection = nil
            if let selectedID, highlight(selectedID) {
                updatePreview()
                return
            }
            if let previous {
                moveHighlight(from: previous, afterAction: false)
            } else {
                palette.selection = 0
                palette.preserveSelection()
                palette.resetToken = UUID()
            }
        }
        updatePreview()
    }

    private var selectedPreviewItemID: String? {
        guard run.state == .running, palette.mode == .extensionCommand, run.ui?.showsPreview == true,
            returning == nil, case .list(let list)? = ui(matching: palette.query)
        else { return nil }
        if let collection,
            collection.queryGeneration != palette.queryGeneration || collection.pageCount == 0
                || collection.isRestoringPages
        {
            return nil
        }
        var index = max(palette.selection, 0)
        for section in list.sections {
            if index < section.items.count { return section.items[index].id }
            index -= section.items.count
        }
        return list.sections.reversed().lazy.compactMap { $0.items.last?.id }.first
    }

    private func isCurrentPreview(_ load: PreviewLoad) -> Bool {
        load.queryGeneration == palette.queryGeneration && load.request.filterID == filterID
            && load.request.itemID == selectedPreviewItemID
    }

    private func updatePreview() {
        defer { quickLook?.closeIfTargetChanged(to: quickLookTarget) }
        guard let itemID = selectedPreviewItemID else { return retirePreview() }
        if let previewLoad, previewLoad.request.itemID == itemID,
            previewLoad.queryGeneration == palette.queryGeneration, previewLoad.request.filterID == filterID
        {
            return
        }
        loadPreview(for: itemID)
    }

    private func loadPreview(for itemID: String) {
        let request = ExtensionWire.PreviewRequest(
            id: UUID(), itemID: itemID, query: palette.query, filterID: filterID)
        previewLoad = PreviewLoad(request: request, queryGeneration: palette.queryGeneration)
        run.send(.loadPreview(request))
    }

    private func retirePreview() {
        guard previewLoad != nil else { return }
        previewLoad = nil
        run.send(.loadPreview(nil))
    }

    private func receivePreview(_ reply: ExtensionWire.PreviewReply) {
        guard let previewLoad, previewLoad.reply == nil, previewLoad.request == reply.request,
            isCurrentPreview(previewLoad)
        else { return }
        self.previewLoad?.reply = reply
    }

    private func isCurrentAction(_ id: UUID) -> Bool {
        currentAction?.id == id && currentAction?.queryGeneration == palette.queryGeneration
    }

    private func clearQuery(for action: UUID) -> Bool {
        guard palette.mode == .extensionCommand, run.ui?.isCollection == true,
            isCurrentAction(action), !palette.query.isEmpty
        else { return false }
        currentAction = nil
        palette.query = ""
        sendSearch("")
        updatePreview()
        return true
    }
}

private nonisolated extension ExtensionUI {
    var pageTemplate: Self {
        switch self {
        case .list(var list):
            list.controls = nil
            return .list(list)
        case .grid(var grid):
            grid.controls = nil
            return .grid(grid)
        case .detail, .form, .menuBar:
            return self
        }
    }

    var showsPreview: Bool {
        if case .list(let list) = self { return list.showsPreview == true }
        return false
    }

    var usesPagination: Bool {
        switch self {
        case .list(let list): list.usesPagination == true
        case .grid(let grid): grid.usesPagination == true
        case .detail, .form, .menuBar: false
        }
    }
}
