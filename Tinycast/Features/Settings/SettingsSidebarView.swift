import SwiftUI

struct SettingsSidebarView: View {
    @Environment(SettingsNavigationState.self) private var navigation
    @State private var query = ""
    @State private var highlighted: SettingsSearchEntry.ID?
    @State private var searching = false

    @Environment(ExtensionCoordinator.self) private var coordinator
    @Environment(MainAppLink.self) private var mainApp
    @Environment(AppSettings.self) private var settings
    @Environment(AliasStore.self) private var aliases
    private var installed: [ExtensionLibrary.Item] {
        guard settings.extensionsEnabled else { return [] }
        return ExtensionLibrary(coordinator: coordinator, mainApp: mainApp, navigation: navigation).items
    }

    private var results: [SettingsSearchEntry] {
        let entries = installed.flatMap { $0.manifest.settingsEntries(aliases: aliases.aliases) }
        return SettingsSearchCatalog.results(for: query, including: entries)
    }

    var body: some View {
        VStack(spacing: 0) {
            if query.isEmpty {
                browse
            } else {
                found
            }
        }
        .searchable(text: $query, isPresented: $searching, placement: .sidebar, prompt: "Search")
        .onExitCommand { query = "" }
        .background(focusShortcut)
        .task(id: coordinator.listingKey) {
            if settings.extensionsEnabled { mainApp.send(.refreshExtensions) }
        }
        .onChange(of: navigation.tab) { _, tab in
            if tab.needsExtensionRefresh { mainApp.send(.refreshExtensions) }
        }
    }

    private var browse: some View {
        List(selection: selection) {
            ForEach(SettingsSection.allCases) { section in
                Section(section.title) {
                    ForEach(section.tabs) { tab in
                        Label {
                            Text(tab.title)
                        } icon: {
                            SettingsTabIcon(tab: tab, size: Theme.Size.settingsSidebarIcon)
                        }
                        .tag(tab)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder private var found: some View {
        let results = results
        if results.isEmpty {
            // Greedy: a finite max height here becomes a constraint that shrinks the whole window.
            ContentUnavailableView.search(text: query)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // A second `List`, so result IDs and `SettingsTab` never share a selection namespace.
            List(selection: $highlighted) {
                Section("Results") {
                    ForEach(results) { entry in
                        SettingsSearchResultRow(entry: entry).tag(entry.id)
                    }
                }
            }
            .listStyle(.sidebar)
            .onChange(of: highlighted) { _, id in
                guard let entry = results.first(where: { $0.id == id }) else { return }
                navigation.select(entry.tab, revealing: entry.target)
            }
        }
    }

    /// ⌘F with no menu item to hang it on; zero-sized so it only ever contributes the shortcut.
    private var focusShortcut: some View {
        Button("Search Settings") { searching = true }
            .keyboardShortcut("f", modifiers: .command)
            .buttonStyle(.plain)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
    }

    /// `List` hands back an optional selection; routing it through `select` records history.
    private var selection: Binding<SettingsTab?> {
        Binding {
            navigation.tab.sidebarTab
        } set: { selection in
            if let selection { navigation.select(selection) }
        }
    }
}

private struct SettingsSearchResultRow: View {
    let entry: SettingsSearchEntry
    @Environment(ExtensionCoordinator.self) private var coordinator

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.title).lineLimit(1)
                Text(entry.breadcrumb)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } icon: {
            if let id = entry.target?.extensionPage?.id, let bundle = coordinator.bundles[id] {
                IconTile(bundle.icon()).frame(
                    width: Theme.Size.settingsSidebarIcon, height: Theme.Size.settingsSidebarIcon)
            } else {
                SettingsTabIcon(tab: entry.tab, size: Theme.Size.settingsSidebarIcon)
            }
        }
        // Centred, not first-baseline: the tile sits against a two-line title and breadcrumb.
        .labelStyle(CenteredLabelStyle())
    }
}

private struct CenteredLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center) {
            configuration.icon
            configuration.title
        }
    }
}
