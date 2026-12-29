import SwiftUI

/// The running view command's screen: its rows, what ↵ and ⌘K send, and the tree it last rendered.
struct ExtensionScreen: PaletteScreen {
    let coordinator: ExtensionCoordinator
    let vm: PaletteState
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void
    let openActions: () -> Void
    let refreshActions: () -> Void
    let scrollToFollow: () -> Void

    private var session: ExtensionScreenSession? {
        vm.mode == .extensionCommand ? coordinator.shown?.screen : nil
    }

    var filter: ExtensionUI.Filter? { session?.filter }

    var filterIndex: Int? {
        guard let session, let filter = session.filter else { return nil }
        return filter.choices.firstIndex { $0.id == session.filterID } ?? 0
    }

    /// Narrowed by the query, so the rows and what is drawn are one list.
    private var ui: ExtensionUI? { session?.ui(matching: vm.query) }

    private var isForm: Bool { session?.form != nil }

    var rows: [ExtensionUI.Row] { ui?.rows ?? [] }

    var hidesSearchField: Bool { isForm }
    var actsWithoutRows: Bool { isForm || session?.emptyState?.action != nil || session?.failedPage != nil }

    var primaryActionTitle: String {
        actionList(at: vm.selection).primary?.action.title
            ?? (session?.failedPage == nil ? "" : String(localized: "Retry"))
    }

    private func actionList(at selection: Int) -> ExtensionScreenSession.Actions {
        session?.actions(at: selection) ?? .init()
    }

    func hasPrimaryAction(at selection: Int) -> Bool {
        actionList(at: selection).primary != nil || session?.failedPage != nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        guard session?.form?.isSubmitting != true else { return false }
        return actionList(at: selection).primary?.action.isEnabled ?? (session?.failedPage != nil)
    }

    func isPrimaryActionDestructive(at selection: Int) -> Bool {
        actionList(at: selection).primary?.action.role == .destructive
    }

    func hasActions(at selection: Int) -> Bool {
        actionList(at: selection).hasMenuRows || session?.failedPage != nil || session?.failedPreview != nil
    }

    func ownsVerticalKeys(at selection: Int) -> Bool { isForm }

    func tab(at selection: Int, backwards: Bool) -> Bool {
        guard let form = session?.form else { return false }
        form.advanceFocus(backwards: backwards)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        let actions = actionList(at: selection)
        let session = session
        let primary = actions.primary
        var shortcuts: Set<ExtensionActionShortcut> = []
        let row = menuItems(
            actions.row, scope: "row:\(actions.rowID ?? "")", preview: nil,
            primaryID: primary?.preview == nil ? primary?.action.id : nil, shortcuts: &shortcuts)
        let preview = menuItems(
            actions.preview, scope: "preview:\(actions.request?.id.uuidString ?? "")",
            preview: actions.request,
            primaryID: primary?.preview == nil ? nil : primary?.action.id, shortcuts: &shortcuts)
        var items = row + preview
        if let failed = session?.failedPreview {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Retry Preview"), systemImage: "arrow.clockwise"
                ) { [weak session] in session?.retryPreview(failed) })
        }
        if let failed = session?.failedPage {
            let retry = PopoverMenuItem(
                title: String(localized: "Retry"), systemImage: "arrow.clockwise"
            ) { [weak session] in
                session?.retryPage(failed)
            }
            items.append(retry)
        }
        return items.isEmpty ? nil : Self.actionMenu(items)
    }

    static func actionMenu(_ items: [PopoverMenuItem], header: String? = nil) -> PopoverMenuContent {
        guard items.contains(where: \.isDestructive) else {
            return PopoverMenuContent(header: header, items: items)
        }
        var ordered: [PopoverMenuItem] = []
        var lastSection: Int?
        for destructive in [false, true] {
            var section = 0
            for (index, var item) in items.enumerated() {
                if item.startsSection { section = index }
                guard item.isDestructive == destructive else { continue }
                // A section title belongs to its group even when its first action moves.
                item.sectionTitle = section == lastSection ? nil : items[section].sectionTitle
                item.startsSection =
                    !ordered.isEmpty && (section != lastSection || ordered.last?.isDestructive != destructive)
                ordered.append(item)
                lastSection = section
            }
        }
        return PopoverMenuContent(header: header, items: ordered)
    }

    private func menuItems(
        _ actions: [ExtensionUI.Action], scope: String, preview: ExtensionWire.PreviewRequest?,
        primaryID: String?, shortcuts: inout Set<ExtensionActionShortcut>
    ) -> [PopoverMenuItem] {
        var items: [PopoverMenuItem] = []
        var followsSection = false
        let session = session
        for action in actions {
            if let group = action.group {
                if group.kind == .section {
                    guard action.isEnabled else { continue }
                    var section = menuItems(
                        group.actions, scope: scope, preview: preview, primaryID: primaryID,
                        shortcuts: &shortcuts)
                    guard !section.isEmpty else { continue }
                    section[0].startsSection = true
                    if !action.title.isEmpty { section[0].sectionTitle = action.title }
                    items += section
                    followsSection = true
                    continue
                }
                let children =
                    action.isEnabled
                    ? menuItems(
                        group.actions, scope: scope, preview: preview, primaryID: nil, shortcuts: &shortcuts)
                    : []
                items.append(
                    PopoverMenuItem(
                        title: action.title, icon: icon(for: action.image ?? .symbol("list.bullet")),
                        isEnabled: action.isEnabled && !children.isEmpty, startsSection: followsSection,
                        submenu: .init(
                            id: "\(scope.utf8.count):\(scope)\(action.id)",
                            content: Self.actionMenu(children, header: action.title))
                    ))
            } else {
                let enabled = action.isEnabled && session?.form?.isSubmitting != true
                let shortcut = action.shortcut.flatMap(ExtensionActionShortcut.init)
                let label: String? =
                    if enabled, let shortcut, shortcuts.insert(shortcut).inserted {
                        shortcut.label
                    } else if action.id == primaryID {
                        isForm ? "⌘↵" : "↵"
                    } else {
                        nil
                    }
                let target = ExtensionScreenSession.Actions.Target(action: action, preview: preview)
                items.append(
                    PopoverMenuItem(
                        title: action.title,
                        icon: icon(
                            for: action.image
                                ?? .symbol(
                                    action.role == .destructive ? "minus.circle" : "arrow.right.circle")),
                        isEnabled: enabled,
                        startsSection: followsSection, shortcut: label,
                        isDestructive: action.role == .destructive
                    ) { [weak session] in session?.perform(target) })
            }
            followsSection = false
        }
        return items
    }

    func activate(at selection: Int) {
        if let target = actionList(at: selection).primary {
            session?.perform(target)
        } else if let failed = session?.failedPage {
            session?.retryPage(failed)
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard case .quickLook = shortcut, let session, let target = session.quickLookTarget else {
            return false
        }
        session.showQuickLook(target)
        return true
    }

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
                onActionsChange: refreshActions, scrollToFollow: scrollToFollow
            )
            .environment(
                \.extensionTileTint, coordinator.shown.flatMap { coordinator.icon(for: $0.id)?.tint }
            )
            .environment(\.extensionRemoteImages, coordinator.remoteImages))
    }

    private func showActions(at selection: Int) {
        vm.selection = selection
        if hasActions(at: selection) { openActions() }
    }

    func filterButton(
        isOpen: Bool, metrics: InterfaceMetrics, action: @escaping () -> Void
    ) -> AnyView? {
        guard let session, let filter = session.filter,
            let option = filter.choices.first(where: { $0.id == session.filterID })
        else { return nil }
        let size = metrics.scaled(Theme.Typography.menuSymbolSize)
        return AnyView(
            HeaderMenuButton(
                title: option.title,
                icon: icon(
                    for: option.image, style: .control, maximumSide: size, tracksScrollVisibility: false),
                isOpen: isOpen, help: "\(filter.title)  ⌘P", action: action
            )
            .accessibilityLabel(Text(filter.title))
            .accessibilityValue(Text(option.title))
            .frame(maxWidth: metrics.size.fileSearchFilterMenuWidth, alignment: .trailing))
    }

    func filterMenu(metrics: InterfaceMetrics) -> PopoverMenuContent? {
        guard let session, let filter = session.filter else { return nil }
        let size = metrics.scaled(Theme.Typography.menuSymbolSize)
        var items: [PopoverMenuItem] = []
        for group in filter.groups {
            let followsGroup = !items.isEmpty
            for (index, option) in group.options.enumerated() {
                items.append(
                    PopoverMenuItem(
                        title: option.title,
                        icon: icon(for: option.image, style: .control, maximumSide: size),
                        sectionTitle: index == 0 ? group.title : nil,
                        startsSection: index == 0 && followsGroup,
                        detail: option.subtitle, isCurrent: option.id == session.filterID
                    ) { [weak session] in session?.selectFilter(option.id) })
            }
        }
        return PopoverMenuContent(header: filter.title, items: items)
    }

    private func icon(
        for image: ExtensionUI.Image?, style: ExtensionImageView.SymbolStyle = .glyph,
        maximumSide: CGFloat? = nil, tracksScrollVisibility: Bool = true
    ) -> PopoverMenuIcon {
        guard let image, let bundle = coordinator.shown?.bundle else { return .blank }
        return ExtensionImageView.menuIcon(
            image, bundle: bundle, session: session, remoteImages: coordinator.remoteImages,
            style: style, maximumSide: maximumSide,
            tracksScrollVisibility: tracksScrollVisibility, surfaceVisible: vm.isVisible)
    }
}
