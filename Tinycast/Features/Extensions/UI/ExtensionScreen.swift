import SwiftUI

/// The running view command's screen: its rows, what ↵ and ⌘K send, and the tree it last rendered.
struct ExtensionScreen: PaletteScreen {
    struct AvailableActions: Equatable {
        let row: [ExtensionUI.Action]
        var preview: [ExtensionUI.Action] = []
        var request: ExtensionWire.PreviewRequest?

        var first: ExtensionUI.Action? { row.first ?? preview.first }
    }

    let coordinator: ExtensionCoordinator
    let vm: PaletteState
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void
    let openActions: () -> Void
    let refreshActions: () -> Void
    let scrollToFollow: () -> Void

    private var session: ExtensionScreenSession? { coordinator.shown?.screen }

    /// Narrowed by the query, so the rows and what is drawn are one list.
    private var ui: ExtensionUI? { session?.ui(matching: vm.query) }

    private var isForm: Bool { session?.form != nil }

    var rows: [ExtensionUI.Row] { ui?.rows ?? [] }

    var hidesSearchField: Bool { isForm }
    var actsWithoutRows: Bool { isForm || session?.emptyState?.action != nil }

    var primaryActionTitle: String {
        let last = max(rows.count - 1, 0)
        return actionList(at: min(max(vm.selection, 0), last)).first?.title ?? ""
    }

    private func actionList(at selection: Int) -> AvailableActions {
        if case .form(let form)? = session?.ui { return AvailableActions(row: form.actions) }
        if let action = session?.emptyState?.action { return AvailableActions(row: [action]) }
        let rows = rows
        guard rows.indices.contains(selection) else { return AvailableActions(row: []) }
        let row = rows[selection]
        guard let preview = session?.preview, preview.request.itemID == row.id,
            let actions = preview.detail?.actions, !actions.isEmpty
        else { return AvailableActions(row: row.actions) }
        return AvailableActions(row: row.actions, preview: actions, request: preview.request)
    }

    func hasPrimaryAction(at selection: Int) -> Bool { actionList(at: selection).first != nil }

    func hasActions(at selection: Int) -> Bool { hasPrimaryAction(at: selection) }

    func ownsVerticalKeys(at selection: Int) -> Bool { isForm }

    func tab(at selection: Int, backwards: Bool) -> Bool {
        guard let form = session?.form else { return false }
        form.advanceFocus(backwards: backwards)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        let actions = actionList(at: selection)
        guard actions.first != nil else { return nil }
        let primaryShortcut = isForm ? "⌘↵" : "↵"
        return PopoverMenuContent(
            items: (actions.row + actions.preview).enumerated().map { index, action in
                PopoverMenuItem(
                    title: action.title, icon: icon(for: action.image),
                    shortcut: index == 0 ? primaryShortcut : nil
                ) {
                    session?.perform(
                        action.id, fromPreview: index < actions.row.count ? nil : actions.request)
                }
            })
    }

    func activate(at selection: Int) {
        let actions = actionList(at: selection)
        guard let action = actions.first else { return }
        session?.perform(action.id, fromPreview: actions.row.isEmpty ? actions.request : nil)
    }

    func secondary(at selection: Int) -> Bool { false }

    /// A Grid moves by visual row and by cell; everything else by the palette's own step.
    func move(_ delta: Int, axis: PaletteAxis, from selection: Int) -> Int? {
        guard case .grid(let grid)? = ui else { return nil }
        let counts = grid.sections.map(\.items.count)
        let count = counts.reduce(0, +)
        switch axis {
        case .vertical:
            guard count > 0 else { return selection }
            let geometry = PaletteGridGeometry(counts: counts, columns: grid.columnCount)
            return delta > 0 ? geometry.down(from: selection) : geometry.up(from: selection)
        case .horizontal:
            guard count > 1 else { return nil }
            return min(max(selection + delta, 0), count - 1)
        }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            ExtensionScreenView(
                session: session, bundle: coordinator.shown?.bundle, vm: vm, ui: ui, selection: selection,
                scroll: scroll,
                openMenuCorner: openMenuCorner, openInputMenu: openInputMenu, onActivate: activate(at:),
                onActions: showActions(at:), actions: actionList(at: selection),
                onActionsChange: refreshActions, scrollToFollow: scrollToFollow))
    }

    private func showActions(at selection: Int) {
        vm.selection = selection
        if hasActions(at: selection) { openActions() }
    }

    private func icon(for image: ExtensionUI.Image?) -> PopoverMenuIcon {
        guard let image, let bundle = coordinator.shown?.bundle else { return .blank }
        switch image.source {
        case .symbol(let name):
            return .symbol(name)
        case .asset(let path):
            return .image(path: bundle.assetsURL.appending(path: path).path, stamp: bundle.iconStamp)
        case .dataFile(let path):
            let url = bundle.dataFolder.appending(path: path)
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            return .image(
                path: url.path,
                stamp: image.revision ?? modified.map { Int($0.timeIntervalSince1970 * 1000) } ?? 0)
        case .deferred:
            return .blank
        case .fileIcon(let path):
            return .file(path: path)
        }
    }
}
