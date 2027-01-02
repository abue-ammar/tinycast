import SwiftUI

struct StorePaletteList: View {
    @Environment(\.metrics) private var metrics
    let screen: StorePaletteScreen
    let selection: Int
    let scroll: ScrollIntent

    private var vm: PaletteState { screen.vm }
    private var coordinator: ExtensionCoordinator { screen.coordinator }

    private struct Results: Equatable {
        let search: ExtensionStoreSearch
        let ids: [String]
    }

    var body: some View {
        let ids = screen.rows.map(\.id)
        let showsHeaders = ids.count > 1
        let selectedID = screen.selectedID(at: selection)
        let headers = Dictionary(
            uniqueKeysWithValues: screen.sections.compactMap { section in
                section.entries.first.map { ($0.id, section.title) }
            })
        if screen.rows.isEmpty {
            empty
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if coordinator.storeRefresh.failed {
                            Label("The Store couldn’t be refreshed.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                                .font(metrics.typography.rowTrailing)
                                .padding(metrics.spacing.md)
                        }
                        ForEach(screen.rows.enumerated(), id: \.element.id) { index, entry in
                            VStack(spacing: 0) {
                                if showsHeaders, let title = headers[entry.id], !title.isEmpty {
                                    SectionHeader(title: title, isFirst: index == 0)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                row(entry, index: index)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, metrics.spacing.md)
                    .padding(
                        .top,
                        metrics.collectionTopInset(
                            firstIsSection: showsHeaders && !coordinator.storeRefresh.failed)
                    )
                    .padding(.bottom, metrics.spacing.md)
                    .hideNativeScrollers()
                    .scrollOriginAnchor()
                }
                .edgeDissolve()
                .thinScrollbar()
                .modifier(ExtensionScroll { vm.storeTopID = $0 })
                .scrollFollowsSelection(
                    scroll, row: selectedID, atOrigin: selection == 0, proxy: proxy,
                    restoredRow: vm.store.topID.flatMap { ids.contains($0) ? $0 : nil }
                )
                .onChange(of: Results(search: screen.search, ids: ids)) { old, new in
                    guard old.search == new.search, old.ids.indices.contains(vm.selection) else { return }
                    // A refresh may move the same extension within its section, or into Featured.
                    let id = old.ids[vm.selection]
                    vm.selection = StorePaletteState.selection(of: id, in: new.ids, fallback: vm.selection)
                    proxy.scrollTo(new.ids[vm.selection])
                }
            }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if coordinator.catalog.index != nil {
            EmptyResults(text: screen.search.emptyTitle, systemImage: screen.search.order.symbol)
        } else if coordinator.storeRefresh.failed {
            EmptyResults(
                text: String(localized: "The Store couldn’t be refreshed."),
                systemImage: SettingsTab.extensionStore.systemImage)
        } else {
            LoadingResults()
        }
    }

    private func row(_ entry: ExtensionIndexFile.Entry, index: Int) -> some View {
        let match = screen.search.matchedCommand(in: entry)
        let subtitle = entry.commands.first { $0.name == match }?.title ?? entry.description
        return StorePaletteRow(
            entry: entry, subtitle: subtitle, badge: coordinator.storeListing(id: entry.id).badge,
            count: coordinator.storeCounts[entry.id], selected: index == selection
        )
        .selectionFrame(index == selection)
        .contentShape(.rect)
        .onTapGesture { vm.selection = index }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                vm.selection = index
                screen.showDetails(entry)
            }
        )
        .onRightClick {
            vm.selection = index
            screen.openActions()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(index == selection ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction {
            vm.selection = index
            screen.showDetails(entry)
        }
        .accessibilityAction(named: "Actions") {
            vm.selection = index
            screen.openActions()
        }
    }
}

private struct StorePaletteRow: View {
    @Environment(\.metrics) private var metrics
    let entry: ExtensionIndexFile.Entry
    let subtitle: String
    let badge: String?
    let count: Int?
    let selected: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            ExtensionStoreIcon(entry: entry, extent: IconCache.appIconBody)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(verbatim: entry.name).font(metrics.typography.rowTitle)
                Text(verbatim: subtitle).font(metrics.typography.rowTrailing).foregroundStyle(.secondary)
                    .truncationMode(.tail)
            }
            Spacer(minLength: metrics.spacing.lg)
            if let badge {
                Text(badge).font(metrics.typography.rowTrailing).foregroundStyle(.secondary)
            }
            StoreIndicators(entry: entry, count: count, inPalette: true)
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(selected ? Theme.Colors.selection : hovered ? Theme.Colors.rowHover : .clear)
        )
        .armedHover($hovered)
    }
}
