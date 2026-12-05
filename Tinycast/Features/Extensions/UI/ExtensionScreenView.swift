import SwiftUI

/// Draws the running command's tree, and tells the command what is searched and selected.
struct ExtensionScreenView: View {
    let session: ExtensionScreenSession?
    let bundle: ExtensionBundle?
    let vm: PaletteState
    /// Already narrowed by the query; nil until the first render.
    let ui: ExtensionUI?
    let selection: Int
    let scroll: ScrollIntent
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void
    let onActivate: (Int) -> Void
    let onActions: (Int) -> Void
    /// What ⌘K lists for the highlighted row.
    let actions: [ExtensionUI.Action]
    let onActionsChange: () -> Void
    let scrollToFollow: () -> Void

    private var selectedRow: String? {
        let rows = ui?.rows ?? []
        return rows.indices.contains(selection) ? rows[selection].id : nil
    }

    var body: some View {
        content
            .id(session?.run.screen?.token)
            .onChange(of: vm.queryGeneration, initial: true) { session?.queryChanged(to: vm.query) }
            .onChange(of: selectedRow) { session?.select(selectedRow) }
            .onChange(of: actions) { onActionsChange() }
            .onChange(of: vm.followToken) { scrollToFollow() }
    }

    @ViewBuilder
    private var content: some View {
        let token = session?.run.screen?.token
        let pageEnd = session.flatMap { session in
            session.nextPage.map { ExtensionPageTrigger(request: $0, load: session.loadNextPage) }
        }
        let noteItem: (String?) -> Void = { id in
            session?.noteScroll(id.map(ExtensionScreenSession.ScrollAnchor.item), on: token)
        }
        switch ui {
        case .list(let list) where pageEnd != nil || !list.sections.allSatisfy(\.items.isEmpty):
            ExtensionListView(
                list: list, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd)
        case .grid(let grid) where pageEnd != nil || !grid.sections.allSatisfy(\.items.isEmpty):
            ExtensionGridView(
                grid: grid, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd)
        case .detail(let detail) where !detail.markdown.isEmpty:
            ExtensionDetailView(
                markdown: detail.markdown, restoredOffset: restoredOffset,
                noteScroll: { session?.noteScroll(.offset($0), on: token) })
        case .list, .grid, .detail:
            empty(isLoading: session?.isLoading == true)
        case .form:
            if let form = session?.form {
                ExtensionFormView(form: form, openMenuCorner: openMenuCorner, openInputMenu: openInputMenu)
                    .id(ObjectIdentifier(form))
            }
        case .menuBar:
            Color.clear
        case nil:
            empty(isLoading: true)
        }
    }

    private func empty(isLoading: Bool) -> some View {
        EmptyResults(
            text: isLoading ? String(localized: "Loading…") : String(localized: "No Results"),
            systemImage: "puzzlepiece.extension")
    }

    private var restoredOffset: CGFloat? {
        if case .offset(let offset)? = session?.scrollToRestore { return offset }
        return nil
    }
}
