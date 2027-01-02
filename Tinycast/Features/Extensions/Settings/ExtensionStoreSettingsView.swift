import SwiftUI

struct ExtensionStoreSettingsView: View {
    @Environment(ExtensionCoordinator.self) private var coordinator
    @Environment(MainAppLink.self) private var mainApp
    @Environment(AppSettings.self) private var settings
    @Environment(SettingsNavigationState.self) private var navigation

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var section: ExtensionStoreSection {
        settings.extensionsEnabled ? navigation.storeSection : .preferences
    }

    var body: some View {
        let library = ExtensionLibrary(coordinator: coordinator, mainApp: mainApp, navigation: navigation)
        let items = library.items
        let page = settings.extensionsEnabled ? navigation.extensionPage : nil
        ZStack {
            if let page {
                management(page, items: items, library: library)
                    .transition(.move(edge: .trailing))
            } else {
                let updates = ExtensionUpdates(items: items, listing: coordinator.storeListing)
                // The grouped Settings form supplies its own top inset.
                VStack(spacing: section == .preferences ? 0 : Theme.Spacing.xxl) {
                    if navigation.storeListingID == nil || !settings.extensionsEnabled {
                        sectionBar(updates: updates.available.count)
                    }
                    Group {
                        switch section {
                        case .discover: discover(library)
                        case .installed: InstalledExtensionsView(items: items, library: library)
                        case .updates: ExtensionUpdatesView(updates: updates, library: library)
                        case .preferences: ExtensionStorePreferences()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transition(.move(edge: .leading))
            }
        }
        .clipped()
        .animation(reduceMotion || !settings.animationsEnabled ? nil : .snappy, value: page != nil)
        .onChange(of: settings.extensionsEnabled, initial: true) { _, enabled in
            if enabled { library.apply(.refreshCatalog) }
        }
    }

    @ViewBuilder private func management(
        _ page: ExtensionPage, items: [ExtensionLibrary.Item], library: ExtensionLibrary
    ) -> some View {
        if let item = items.first(where: { $0.id == page.id }) {
            ExtensionPageView(page: page, item: item, library: library)
                .id(item.id)
        } else if !coordinator.hasScanned || mainApp.status.extensions == nil {
            ProgressView()
        } else {
            ContentUnavailableView {
                Label("Extension unavailable", systemImage: "puzzlepiece.extension")
            } actions: {
                Button("Installed", action: navigation.showInstalledExtensions)
            }
        }
    }

    private func sectionBar(updates: Int) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            sectionButton(.discover, title: "Discover")
            sectionButton(.installed, title: "Installed")
            sectionButton(.updates, title: "Updates", count: updates)
            sectionButton(.preferences, title: "Settings")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.top, Theme.Spacing.xl)
    }

    private func sectionButton(
        _ section: ExtensionStoreSection, title: LocalizedStringResource, count: Int = 0
    ) -> some View {
        let selected = self.section == section
        return Button {
            navigation.showStoreSection(section)
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Text(title).fontWeight(.medium).lineLimit(1)
                if count > 0 {
                    Text(count, format: .number)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xxs)
                        .background(.tint, in: .capsule)
                }
            }
            .foregroundStyle(selected ? .primary : .secondary)
            .padding(.horizontal, Theme.Spacing.xl)
            .frame(height: Theme.Size.settingsControlHeight)
            .background(selected ? Theme.Colors.selection : .clear, in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .settingsEnabled(settings.extensionsEnabled || section == .preferences)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func discover(_ library: ExtensionLibrary) -> some View {
        VStack(spacing: Theme.Spacing.lg) {
            if let index = library.catalog {
                if coordinator.storeRefresh.failed {
                    HStack {
                        Label("The Store couldn’t be refreshed.", systemImage: "exclamationmark.triangle")
                        Button("Retry") { library.apply(.refreshCatalog) }
                    }
                    .padding(.top, Theme.Spacing.lg)
                }
                if let id = navigation.storeListingID {
                    let listing = coordinator.storeListing(id: id)
                    if let entry = listing.entry {
                        StoreListingPage(entry: entry, listing: listing, library: library)
                            .id(entry.id + "/" + entry.archive.sha256)
                    } else {
                        ContentUnavailableView {
                            Label("Extension unavailable", systemImage: "puzzlepiece.extension")
                        } actions: {
                            Button("Extension Store") { navigation.select(.extensionStore) }
                        }
                    }
                } else {
                    ExtensionStoreBrowser(
                        index: index, counts: coordinator.storeCounts,
                        badge: { coordinator.storeListing(id: $0).badge }
                    ) { entry in
                        StoreListingPage(
                            entry: entry, listing: coordinator.storeListing(id: entry.id), library: library
                        )
                        .id(entry.id + "/" + entry.archive.sha256)
                    }
                }
            } else if coordinator.storeRefresh.failed {
                ContentUnavailableView {
                    Label("The Store couldn’t be refreshed.", systemImage: "bag")
                } actions: {
                    Button("Retry") { library.apply(.refreshCatalog) }
                }
            } else {
                ProgressView()
            }
        }
    }
}

struct ExtensionStoreBrowser<SingleListing: View>: View {
    let index: ExtensionIndex
    let counts: [String: Int]
    let badge: (String) -> String?
    @ViewBuilder let singleListing: (ExtensionIndexFile.Entry) -> SingleListing
    @Environment(SettingsNavigationState.self) private var navigation
    @FocusState private var focusedID: String?

    var body: some View {
        @Bindable var navigation = navigation
        let search = navigation.storeSearch
        let sections = search.sections(in: index, counts: navigation.storeRanking ?? counts)
        StoreFilters(
            search: $navigation.storeSearch,
            orders: ExtensionStoreSearch.Order.available(counts: navigation.storeRanking ?? counts),
            categories: ExtensionStoreSearch.categories(in: index),
            authors: ExtensionStoreSearch.authors(in: index)
        ) {
            if sections.isEmpty {
                ContentUnavailableView {
                    Label(search.emptyTitle, systemImage: search.order.symbol)
                } actions: {
                    Button("Clear Filters") { navigation.storeSearch = ExtensionStoreSearch() }
                }
            } else if let entry = sections.first?.entries.first, index.listings.count == 1 {
                singleListing(entry)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                        ForEach(sections) { section in
                            if section.id == "featured" {
                                StoreFeaturedCarousel(entries: section.entries) { entry in
                                    card(entry, featured: true)
                                }
                                .id("section/featured")
                            } else {
                                grid(section, total: sections.reduce(0) { $0 + $1.entries.count })
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.xxl)
                    .padding(.bottom, Theme.Spacing.xxl)
                }
                // Leave room inside the scroll view for the glass arrows to expand on press.
                .contentMargins(.top, Theme.Spacing.xs, for: .scrollContent)
                .scrollPosition(id: $navigation.storeScrollID, anchor: .top)
            }
        }
        .onAppear { focusedID = navigation.storeSelectionID }
        .onChange(of: search) { previous, current in
            if previous.order != current.order {
                // New totals may update a row without moving it under the pointer.
                navigation.storeRanking = current.order == .popular ? counts : nil
            }
            navigation.storeFeaturedIndex = 0
            navigation.storeSelectionID = nil
            navigation.storeScrollID = sections.first.map { "section/\($0.id)" }
        }
    }

    private func grid(_ section: ExtensionStoreSearch.Section, total: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: section.title).font(.title3.bold())
                Text(total, format: .number).foregroundStyle(.secondary)
            }
            .frame(minHeight: Theme.Size.storeGalleryButton)
            .accessibilityAddTraits(.isHeader)
            .id("section/\(section.id)")
            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: Theme.Size.storeGridColumn), spacing: Theme.Spacing.xl)
                ],
                spacing: Theme.Spacing.xl
            ) {
                ForEach(section.entries) { entry in
                    card(entry, featured: false).id("\(section.id)/\(entry.id)")
                }
            }
            .scrollTargetLayout()
        }
    }

    private func card(_ entry: ExtensionIndexFile.Entry, featured: Bool) -> some View {
        Button {
            navigation.showStoreListing(id: entry.id)
        } label: {
            StoreGridItem(
                entry: entry, featured: featured,
                matched: navigation.storeSearch.matchedCommand(in: entry),
                count: counts[entry.id], badge: badge(entry.id))
        }
        .buttonStyle(.plain)
        .focused($focusedID, equals: entry.id)
    }
}

private struct StoreFeaturedCarousel<Card: View>: View {
    let entries: [ExtensionIndexFile.Entry]
    @ViewBuilder let card: (ExtensionIndexFile.Entry) -> Card
    @Environment(SettingsNavigationState.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columns = 0

    var body: some View {
        let count = entries.count
        let last = max(0, count - columns)
        let current = min(navigation.storeFeaturedIndex, last)
        // Restore the leading card once the scroll view has its actual width.
        let position = Binding<Int?>(
            get: { columns > 0 ? current : nil },
            set: { index in
                if let index, columns > 0 { navigation.storeFeaturedIndex = min(index, last) }
            })
        VStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                Text("Featured").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if last > 0 {
                    GalleryButton(title: "Previous", symbol: "chevron.left") {
                        withAnimation(reduceMotion ? nil : .snappy) { position.wrappedValue = current - 1 }
                    }
                    .settingsEnabled(current > 0)
                    GalleryButton(title: "Next", symbol: "chevron.right") {
                        withAnimation(reduceMotion ? nil : .snappy) { position.wrappedValue = current + 1 }
                    }
                    .settingsEnabled(current < last)
                }
            }
            .frame(minHeight: Theme.Size.storeGalleryButton)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.xl) {
                    ForEach(entries.enumerated(), id: \.element.id) { index, entry in
                        card(entry)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                let slots = featuredColumnCount(for: width)
                                let gap = Theme.Spacing.xl
                                let available =
                                    count > slots ? width - Theme.Size.storeFeaturedPeek : width + gap
                                return max(0, available / CGFloat(slots) - gap)
                            }
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollPosition(id: position, anchor: .leading)
        }
        .onGeometryChange(for: Int.self) { geometry in
            featuredColumnCount(for: geometry.size.width)
        } action: {
            columns = $0
        }
    }
}

private nonisolated func featuredColumnCount(for width: CGFloat) -> Int {
    let gap = Theme.Spacing.xl
    return max(1, Int((width + gap) / (Theme.Size.storeFeaturedColumn + gap)))
}

private struct StoreGridItem: View {
    let entry: ExtensionIndexFile.Entry
    let featured: Bool
    let matched: String?
    let count: Int?
    let badge: String?
    @State private var hovered = false

    var body: some View {
        Group {
            if featured { feature } else { card }
        }
        .contentShape(.rect)
        .onHover { hovered = $0 }
    }

    private var feature: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                ExtensionStoreIcon(entry: entry)
                    .frame(width: Theme.Size.storeFeaturedIcon, height: Theme.Size.storeFeaturedIcon)
                Spacer()
                StoreIndicators(entry: entry, count: count).font(.callout)
            }
            .padding(.bottom, Theme.Spacing.xs)
            Text(verbatim: entry.name).font(.title2.bold()).lineLimit(1)
            Text(verbatim: entry.description)
                .lineLimit(2, reservesSpace: true)
                .lineSpacing(Theme.Spacing.xxs)
            byline.font(.caption).padding(.top, Theme.Spacing.xs)
        }
        .foregroundStyle(.white)
        .padding(Theme.Spacing.xl)
        .background {
            let tint = IconTilePaint.fill(entry.storeTint, shaded: true)
            ZStack {
                Rectangle().fill(tint)
                Canvas { context, size in
                    let radius = size.width * 0.52
                    for step in 0..<14 {
                        let offset = CGFloat(step) * size.height / 12
                        let ring = CGRect(
                            x: size.width - radius - offset, y: -radius + offset / 2,
                            width: radius * 2, height: radius * 2)
                        context.stroke(
                            Path(ellipseIn: ring), with: .color(.white.opacity(0.18)), lineWidth: 1)
                    }
                }
                LinearGradient(
                    colors: [.black.opacity(0.05), .black.opacity(hovered ? 0.49 : 0.6)],
                    startPoint: .topTrailing, endPoint: .bottomLeading)
            }
        }
        .clipShape(.rect(cornerRadius: Theme.Radius.menuPanel))
    }

    private var byline: some View {
        HStack(spacing: Theme.Spacing.sm) {
            StoreByline(author: entry.author)
            if let badge {
                Spacer(minLength: 0)
                Text(verbatim: badge).font(.caption).lineLimit(1).help(Text(verbatim: badge))
            }
        }
    }

    private var card: some View {
        let command = entry.commands.first { $0.name == matched }
        return VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(spacing: Theme.Spacing.xl) {
                ExtensionStoreIcon(entry: entry)
                    .frame(width: Theme.Size.storeGridIcon, height: Theme.Size.storeGridIcon)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text(verbatim: entry.name).font(.title3.bold()).lineLimit(1)
                            .help(Text(verbatim: entry.name))
                        Spacer(minLength: 0)
                        StoreIndicators(entry: entry, count: count)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    byline.font(.callout).foregroundStyle(.secondary)
                }
            }
            Text(verbatim: command?.title ?? entry.description)
                .foregroundStyle(.secondary)
                .lineSpacing(Theme.Spacing.xxs)
                .lineLimit(2, reservesSpace: true)
        }
        .extensionStoreCard(hovered: hovered)
    }
}

private struct StoreListingPage: View {
    let entry: ExtensionIndexFile.Entry
    let listing: ExtensionStoreListing
    let library: ExtensionLibrary
    @State private var preview: Int?
    @State private var page = StoreDetailTab.overview

    var body: some View {
        let match = library.navigation.storeSearch.matchedCommand(in: entry)
        ExtensionStoreDetail(
            entry: entry, listing: listing, count: library.coordinator.storeCounts[entry.id],
            matchedCommand: match, preview: $preview, page: $page
        ) {
            ExtensionStoreAction(id: entry.id, listing: listing, library: library)
                .buttonStyle(.borderedProminent)
            if listing.isInstalled {
                Button("Configure Extension") {
                    library.navigation.select(
                        .extensions, revealing: .installed(ExtensionPage(id: entry.id)))
                }
            }
        }
        .onChange(of: match, initial: true) { _, command in
            page = command == nil ? .overview : .commands
        }
    }
}

struct ExtensionStoreAction: View {
    let id: String
    let listing: ExtensionStoreListing
    let library: ExtensionLibrary

    var body: some View {
        if listing.canCancel {
            StoreTransferButton(listing: listing) { library.apply(.cancelInstall(id: id)) }
        } else if let title = listing.actionTitle, listing.canInstall, let entry = listing.entry {
            Button(title) {
                library.apply(.install(id: entry.id, version: entry.version, sha256: entry.archive.sha256))
            }
        } else if listing.needsAppUpdate {
            Button("Update Tinycast") { library.mainApp.send(.checkForUpdates) }
        }
    }
}
