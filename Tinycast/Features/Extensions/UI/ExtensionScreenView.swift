import SwiftUI

/// Draws the running command's tree, and tells the command what is searched and selected.
struct ExtensionScreenView: View {
    @Environment(\.metrics) private var metrics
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
    let actions: ExtensionScreenSession.Actions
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
        let loadImage: (String) async -> String? = { [weak run = session?.run] key in
            await run?.loadImage(key, on: token)
        }
        switch ui {
        case .list(let list) where pageEnd != nil || !list.sections.allSatisfy(\.items.isEmpty):
            let rows = ExtensionListView(
                list: list, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd, loadImage: loadImage)
            if list.showsPreview == true {
                listWithPreview(rows)
            } else {
                rows
            }
        case .grid(let grid) where pageEnd != nil || !grid.sections.allSatisfy(\.items.isEmpty):
            ExtensionGridView(
                grid: grid, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd, loadImage: loadImage)
        case .detail(let detail) where !detail.markdown.isEmpty || detail.metadata?.isEmpty == false:
            ExtensionDetailView(
                detail: detail, restoredOffset: restoredOffset,
                noteScroll: { session?.noteScroll(.offset($0), on: token) })
        case .list, .grid, .detail:
            empty(isLoading: session?.isLoading == true, state: session?.emptyState)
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

    private func listWithPreview(_ rows: ExtensionListView) -> some View {
        GeometryReader { geometry in
            let divider = Theme.Size.hairline
            let sideBySide =
                geometry.size.width >= metrics.size.extensionPreviewPaneMinimumWidth * 2 + divider
            let layout =
                sideBySide
                ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                rows.frame(
                    width: sideBySide ? (geometry.size.width - divider) / 2 : nil,
                    height: sideBySide ? nil : max(0, (geometry.size.height - divider) / 2))
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: sideBySide ? divider : nil, height: sideBySide ? nil : divider)
                    .accessibilityHidden(true)
                previewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private var previewPane: some View {
        if let preview = session?.preview, let detail = preview.detail {
            ExtensionDetailView(detail: detail)
                .id(preview.request.id)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Preview")
        } else if session?.isLoadingPreview == true {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Loading…")
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    private func empty(isLoading: Bool, state: ExtensionUI.EmptyState? = nil) -> some View {
        let icon =
            switch state?.kind {
            case .noData: "tray"
            case .noMatches: "magnifyingglass"
            case .permissionDenied: "lock.shield"
            case .failure: "exclamationmark.triangle"
            case nil: "puzzlepiece.extension"
            }
        return EmptyResults(
            text: state?.title
                ?? (isLoading ? String(localized: "Loading…") : String(localized: "No Results")),
            detail: state?.message, systemImage: icon)
    }

    private var restoredOffset: CGFloat? {
        if case .offset(let offset)? = session?.scrollToRestore { return offset }
        return nil
    }
}
