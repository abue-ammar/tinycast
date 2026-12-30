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

    private struct Selection: Equatable {
        let id: String?
        let generation: UUID?
    }

    private var selectedRow: Selection {
        let rows = ui?.rows ?? []
        let id = rows.indices.contains(selection) ? rows[selection].id : nil
        return Selection(id: id, generation: session?.selectionGeneration)
    }

    var body: some View {
        content
            .id(session?.run.screen?.token)
            .environment(\.extensionMediaVisible, vm.isVisible)
            .onChange(of: vm.queryGeneration, initial: true) { session?.queryChanged(to: vm.query) }
            .onChange(of: selectedRow) { _, row in session?.select(row.id) }
            .onChange(of: actions) { onActionsChange() }
            .onChange(of: session?.failedPage) { onActionsChange() }
            .onChange(of: session?.failedPreview) { onActionsChange() }
            .onChange(of: vm.followToken) { scrollToFollow() }
    }

    @ViewBuilder
    private var content: some View {
        let token = session?.run.screen?.token
        let pageEnd = session.map(ExtensionPageFooter.init)
        let hasNextPage = session?.nextPage != nil
        let noteItem: (String?) -> Void = { id in
            session?.noteScroll(id.map(ExtensionScreenSession.ScrollAnchor.item), on: token)
        }
        let loadImage: (String) async -> String? = { [weak run = session?.run] key in
            await run?.loadImage(key, on: token)
        }
        switch ui {
        case .list(let list) where hasNextPage || !list.sections.allSatisfy(\.items.isEmpty):
            let rows = ExtensionListView(
                list: list, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd, loadImage: loadImage
            )
            .id(list.handlesSearch || list.usesPagination == true ? nil : vm.query)
            if list.showsPreview == true {
                listWithPreview(rows, loadImage: loadImage)
            } else {
                rows
            }
        case .grid(let grid) where hasNextPage || !grid.sections.allSatisfy(\.items.isEmpty):
            ExtensionGridView(
                grid: grid, bundle: bundle, selection: selection, scroll: scroll,
                onSelect: { vm.selection = $0 }, onActivate: onActivate, onActions: onActions,
                noteScroll: noteItem, pageEnd: pageEnd, loadImage: loadImage)
        case .detail(let detail)
        where !detail.markdown.isEmpty || detail.metadata?.isEmpty == false
            || session?.quickLookTarget != nil:
            ExtensionDetailView(
                detail: detail, bundle: bundle, loadImage: loadImage, openQuickLook: quickLookAction,
                restoredOffset: restoredOffset,
                noteScroll: { session?.noteScroll(.offset($0), on: token) })
        case .list, .grid, .detail, nil:
            // Separate loading branches restart the spinner on the first page.
            if ui == nil || session?.isLoading == true {
                LoadingResults()
            } else {
                empty(state: session?.emptyState, loadImage: loadImage)
            }
        case .form(let tree):
            if let session, let form = session.form {
                ExtensionFormView(
                    form: form, columns: tree.columns, canChoose: session.canChoose, choose: session.choose,
                    openMenuCorner: openMenuCorner, openInputMenu: openInputMenu
                )
                .id(ObjectIdentifier(form))
            }
        case .menuBar:
            Color.clear
        }
    }

    private func listWithPreview(
        _ rows: some View, loadImage: @escaping (String) async -> String?
    ) -> some View {
        GeometryReader { geometry in
            let divider = Theme.Size.hairline
            let listWidth = metrics.size.clipboardListWidth
            let sideBySide =
                geometry.size.width >= listWidth + divider + metrics.size.extensionPreviewPaneMinimumWidth
            let layout =
                sideBySide
                ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                rows.frame(
                    width: sideBySide ? listWidth : nil,
                    height: sideBySide ? nil : max(0, (geometry.size.height - divider) / 2))
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: sideBySide ? divider : nil, height: sideBySide ? nil : divider)
                    .accessibilityHidden(true)
                previewPane(loadImage: loadImage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func previewPane(loadImage: @escaping (String) async -> String?) -> some View {
        if let session, let failed = session.failedPreview {
            VStack(spacing: metrics.spacing.sm) {
                Text("Couldn’t load preview.")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                BarButton(action: { session.retryPreview(failed) }) {
                    Text("Retry").font(metrics.typography.bar)
                }
            }
            .padding(metrics.spacing.md)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Preview")
        } else if let preview = session?.preview, let detail = preview.detail {
            ExtensionDetailView(
                detail: detail, bundle: bundle, loadImage: loadImage, openQuickLook: quickLookAction
            )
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

    private var quickLookAction: (() -> Void)? {
        guard let session, let target = session.quickLookTarget else { return nil }
        return { [weak session] in session?.showQuickLook(target) }
    }

    @ViewBuilder
    private func empty(
        state: ExtensionUI.EmptyState?,
        loadImage: ((String) async -> String?)? = nil
    ) -> some View {
        let failed = session?.failedPage != nil
        let title =
            state?.title
            ?? (failed ? String(localized: "Couldn’t load results.") : String(localized: "No Results"))
        if let image = state?.image {
            EmptyResults(text: title, detail: state?.message) {
                ExtensionImageView(
                    image: image, bundle: bundle, side: metrics.size.resultRowIcon, symbolStyle: .glyph,
                    loadImage: loadImage, tracksScrollVisibility: false
                )
                .accessibilityHidden(true)
            }
        } else {
            EmptyResults(text: title, detail: state?.message, systemImage: emptySymbol(state, failed: failed))
        }
    }

    private func emptySymbol(_ state: ExtensionUI.EmptyState?, failed: Bool) -> String {
        switch state?.kind {
        case .noData: "tray"
        case .noMatches: "magnifyingglass"
        case .permissionDenied: "lock.shield"
        case .failure: "exclamationmark.triangle"
        case nil: failed ? "exclamationmark.triangle" : "puzzlepiece.extension"
        }
    }

    private var restoredOffset: CGFloat? {
        if case .offset(let offset)? = session?.scrollToRestore { return offset }
        return nil
    }
}
