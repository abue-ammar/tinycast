import SwiftUI

/// Draws the running command's tree, and tells the command what is searched and selected.
struct ExtensionScreenView: View {
    let coordinator: ExtensionCoordinator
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
            .onChange(of: vm.query) { coordinator.queryChanged(to: vm.query) }
            .onChange(of: selectedRow) { coordinator.select(selectedRow) }
            .onChange(of: actions) { onActionsChange() }
            .onChange(of: vm.followToken) { scrollToFollow() }
    }

    @ViewBuilder
    private var content: some View {
        switch ui {
        case .list(let list) where !list.sections.allSatisfy(\.items.isEmpty):
            ExtensionListView(
                list: list, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions)
        case .grid(let grid) where !grid.sections.allSatisfy(\.items.isEmpty):
            ExtensionGridView(
                grid: grid, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions)
        case .detail(let detail) where !detail.markdown.isEmpty:
            ExtensionDetailView(markdown: detail.markdown)
        case .list, .grid, .detail:
            empty(isLoading: ui?.isLoading == true)
        case .form:
            if let form = coordinator.form {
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

    private var bundle: ExtensionBundle? { coordinator.shown?.bundle }
}
