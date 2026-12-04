import SwiftUI

/// Draws the running command's tree, and tells the command what is searched and selected.
struct ExtensionScreenView: View {
    /// Which session answers searches; a change hands it text typed before it could.
    private struct SearchTarget: Equatable {
        let session: ObjectIdentifier?
        let handlesSearch: Bool
    }

    private struct Highlight: Equatable {
        let revision: Int
        let query: String
        let row: String?
    }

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
    let scrollToFollow: () -> Void

    private var session: ExtensionSession? { coordinator.shown?.session }
    private var handlesSearch: Bool { ui?.handlesSearch == true }

    private var searchTarget: SearchTarget {
        SearchTarget(session: session.map(ObjectIdentifier.init), handlesSearch: handlesSearch)
    }

    private var highlight: Highlight {
        let rows = ui?.rows ?? []
        return Highlight(
            revision: session?.revision ?? 0, query: vm.query,
            row: rows.indices.contains(selection) ? rows[selection].id : nil)
    }

    var body: some View {
        content
            .onChange(of: vm.query) { coordinator.search(vm.query) }
            .onChange(of: searchTarget) { _, target in
                guard target.handlesSearch, !vm.query.isEmpty else { return }
                coordinator.search(vm.query)
            }
            .onChange(of: highlight) { old, new in highlightChanged(from: old, to: new) }
    }

    /// A render that moves the highlighted row takes the highlight along, so ↵ still means that row.
    private func highlightChanged(from old: Highlight, to new: Highlight) {
        guard old.row != new.row else { return }
        if old.revision != new.revision, old.query == new.query, !handlesSearch, let row = old.row,
            let index = ui?.rows.firstIndex(where: { $0.id == row })
        {
            vm.selection = index
            scrollToFollow()
            return
        }
        coordinator.select(new.row)
    }

    @ViewBuilder
    private var content: some View {
        switch ui {
        case .list(let list) where !list.sections.allSatisfy(\.items.isEmpty):
            ExtensionListView(
                list: list, assets: assets, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions)
        case .grid(let grid) where !grid.sections.allSatisfy(\.items.isEmpty):
            ExtensionGridView(
                grid: grid, assets: assets, selection: selection, scroll: scroll,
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

    private var assets: URL? { coordinator.shown?.bundle.assetsURL }
}
