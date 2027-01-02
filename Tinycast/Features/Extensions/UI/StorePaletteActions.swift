import SwiftUI

extension StorePaletteScreen {
    /// A concurrent install can change what Return would do at an open menu's row index.
    struct MenuSource: Equatable {
        let revision: UInt64?
        let id: String?
        let action: String?
        let canRun: Bool
        let installed: Bool
        let hasCounts: Bool
    }

    var menuSource: MenuSource {
        let id = selectedID(at: vm.clampedSelection(rowCount: rows.count))
        let listing = id.map { coordinator.storeListing(id: $0) }
        return MenuSource(
            revision: enabled ? coordinator.catalog.index?.file.revision : nil, id: id,
            action: listing?.actionTitle, canRun: listing?.canRun == true,
            installed: listing?.isInstalled == true, hasCounts: !coordinator.storeCounts.isEmpty)
    }

    func primary(at selection: Int) -> PopoverMenuItem? {
        guard enabled else { return manage }
        if vm.mode == .storePreview {
            return PopoverMenuItem(title: String(localized: "Close"), systemImage: "xmark") {
                vm.showStorePreview(nil)
            }
        }
        if isBrowsing {
            guard rows.indices.contains(selection) else {
                if canClearFilters { return clearFilters }
                return coordinator.catalog.index == nil && coordinator.storeRefresh.failed ? refresh : nil
            }
            let entry = rows[selection]
            return PopoverMenuItem(title: String(localized: "Show Details"), systemImage: "info.circle") {
                showDetails(entry)
            }
        }
        guard let id = vm.store.id else { return nil }
        return listingActions(id: id).first
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard hasActions(at: selection) else { return nil }
        let id = selectedID(at: selection)
        var items: [PopoverMenuItem] = []
        if isBrowsing, id != nil, let item = primary(at: selection) { items.append(item) }
        if let id { items += listingActions(id: id) }
        if !items.isEmpty { items[0].shortcut = "↵" }
        if isBrowsing, let index = coordinator.catalog.index {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Sort By"), icon: .symbol("arrow.up.arrow.down"),
                    startsSection: true, submenu: .init(id: "store-sort", content: orderMenu)))
            if let id, let author = index.listing(for: id)?.author, vm.store.search.author != author.github {
                items.append(
                    PopoverMenuItem(title: String(localized: "More by \(author.name)"), systemImage: "person")
                    {
                        vm.store.search.author = author.github
                        vm.store.search.category = nil
                        vm.store.search.order = .name
                        vm.store.ranking = nil
                        vm.query = ""
                        vm.resetToken = UUID()
                    })
            }
        }
        if canClearFilters { items.append(clearFilters) }
        items.append(refresh)
        items.append(manage)
        if let id, coordinator.storeListing(id: id).isInstalled {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Uninstall"), systemImage: "trash",
                    startsSection: true, isDestructive: true
                ) { confirmUninstall(id) })
        }
        let title = id.flatMap { coordinator.catalog.index?.listing(for: $0)?.name }
        return PopoverMenuContent(header: title ?? SettingsTab.extensionStore.title, items: items)
    }

    private var canClearFilters: Bool {
        isBrowsing && coordinator.catalog.index != nil && search != ExtensionStoreSearch()
    }

    private var clearFilters: PopoverMenuItem {
        PopoverMenuItem(title: String(localized: "Clear Filters"), systemImage: "xmark.circle") {
            vm.store = StorePaletteState()
            vm.query = ""
            vm.resetToken = UUID()
        }
    }

    private var orderMenu: PopoverMenuContent {
        let filter = StorePaletteFilter(
            vm: vm, index: coordinator.catalog.index, counts: coordinator.storeCounts)
        return PopoverMenuContent(items: filter.orderItems)
    }

    private var manage: PopoverMenuItem {
        PopoverMenuItem(title: String(localized: "Manage Extensions"), systemImage: "puzzlepiece.extension") {
            core.paletteCoordinator.hidePalette(restoreFocus: false)
            core.settingsCoordinator.showSettings(tab: .extensions)
        }
    }

    private var refresh: PopoverMenuItem {
        PopoverMenuItem(
            title: String(localized: "Refresh"), systemImage: "arrow.clockwise",
            shortcut: "⌘R"
        ) { coordinator.refreshStore() }
    }

    private func listingActions(id: String) -> [PopoverMenuItem] {
        var items: [PopoverMenuItem] = []
        let listing = coordinator.storeListing(id: id)
        // The first install belongs on the page that shows this version's permissions.
        if let title = listing.actionTitle, let entry = listing.entry,
            !isBrowsing || listing.isInstalled || listing.canCancel
        {
            items.append(
                PopoverMenuItem(title: title, systemImage: listing.canCancel ? "xmark" : "arrow.down.circle")
                {
                    if listing.canCancel {
                        coordinator.installer.cancel(id)
                    } else if !coordinator.installer.install(
                        id: id, version: entry.version, sha256: entry.archive.sha256)
                    {
                        core.showMessage(String(localized: "Couldn’t start the installation."), tone: .danger)
                    }
                })
        }
        if isBrowsing, listing.canRun, let command = runCommand(id) { items.append(command) }
        if listing.needsAppUpdate {
            items.append(
                PopoverMenuItem(title: String(localized: "Update Tinycast"), systemImage: "arrow.down.circle")
                {
                    core.launcherCoordinator.runCommand(.checkForUpdates)
                })
        }
        if listing.isInstalled {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Configure Extension"), systemImage: "slider.horizontal.3",
                    shortcut: "⌘E"
                ) { core.openExtensionSettings(ExtensionPage(id: id)) })
        }
        if !isBrowsing, let entry = listing.entry, !entry.screenshots.isEmpty {
            items.append(
                PopoverMenuItem(title: String(localized: "Preview"), systemImage: "photo") {
                    vm.showStorePreview(0)
                })
        }
        return items
    }

    private func runCommand(_ id: String) -> PopoverMenuItem? {
        guard let bundle = coordinator.bundles[id] else { return nil }
        let match = coordinator.catalog.index?.listing(for: id).flatMap { search.matchedCommand(in: $0) }
        let commands = ExtensionStoreSearch.orderedCommands(bundle.manifest.commands, matching: match)
        let items = commands.map { command in
            PopoverMenuItem(title: command.title, systemImage: "play") {
                coordinator.run(ExtensionCommandID(extensionID: id, command: command.name))
            }
        }
        guard items.count > 1 else { return items.first }
        return PopoverMenuItem(
            title: String(localized: "Run Command"), icon: .symbol("play"),
            submenu: .init(
                id: Self.commandsMenuID,
                content: PopoverMenuContent(header: bundle.manifest.name, items: items)))
    }

    private func confirmUninstall(_ id: String) {
        guard let bundle = coordinator.bundles[id] else { return }
        let name = bundle.manifest.name
        Task { [core, coordinator] in
            guard
                await core.confirm(
                    title: String(localized: "Uninstall \(name)?"),
                    message: coordinator.uninstallWarning(for: id),
                    symbol: "trash", confirmTitle: String(localized: "Uninstall"))
            else { return }
            guard coordinator.bundles[id] == bundle else { return }
            coordinator.uninstall(id) { outcome in
                switch outcome {
                case .success: break
                case .failure:
                    core.showMessage(String(localized: "\(name) couldn't be uninstalled."), tone: .danger)
                case .cleanupFailed:
                    core.showMessage(
                        String(
                            localized:
                                "\(name) was removed, but some data, shortcuts or saved credentials may remain."
                        ),
                        tone: .danger)
                }
            }
        }
    }
}
