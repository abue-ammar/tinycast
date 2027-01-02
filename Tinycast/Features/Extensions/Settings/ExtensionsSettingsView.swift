import SwiftUI

struct ExtensionStorePreferences: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SettingsNavigationState.self) private var navigation

    var body: some View {
        @Bindable var settings = settings
        let enabled = settings.extensionsEnabled
        Form {
            Section {
                HStack(spacing: Theme.Spacing.lg) {
                    SettingsFeatureToggleLabel(
                        anchor: .extensionsExtensions, title: "Enable Extensions",
                        subtitle: enabled
                            ? "Use commands and widgets from installed extensions."
                            : "Your extensions and their settings are saved.")
                    Spacer(minLength: 0)
                    Toggle(
                        "Enable Extensions",
                        isOn: Binding(
                            get: { settings.extensionsEnabled },
                            set: { value in
                                // The disabled Store can have opened from any section. Keep the switch in place.
                                navigation.showStoreSection(.preferences)
                                settings.extensionsEnabled = value
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .settingsAnchor(.extensionsExtensions)
                HStack {
                    SettingsRowTitle(.extensionsUpdates, "Automatic updates")
                    Spacer()
                    if enabled {
                        Toggle("Automatic updates", isOn: $settings.automaticallyUpdateExtensions)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    } else {
                        if settings.automaticallyUpdateExtensions {
                            Text("Paused").foregroundStyle(.secondary)
                        } else {
                            Text("Off").foregroundStyle(.secondary)
                        }
                    }
                }
                .settingsAnchor(.extensionsUpdates)
            }

            FeatureCommandsSection(owner: .extensions, anchor: .extensionsCommands)
                .settingsEnabled(enabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.extensions)
    }
}

struct InstalledExtensionsView: View {
    let items: [ExtensionLibrary.Item]
    let library: ExtensionLibrary

    var body: some View {
        @Bindable var navigation = library.navigation
        let query = navigation.installedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = items.filter { $0.matches(query) }
        if items.isEmpty {
            ContentUnavailableView {
                Label("No Installed Extensions", systemImage: "puzzlepiece.extension")
            } actions: {
                Button("Discover") { navigation.showStoreSection(.discover) }
            }
        } else {
            VStack(spacing: Theme.Spacing.xl) {
                if items.count >= 8 || !navigation.installedQuery.isEmpty {
                    StoreSearchField(
                        prompt: "Search installed extensions…", query: $navigation.installedQuery
                    )
                    .padding(.horizontal, Theme.Spacing.xxl)
                }
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .padding(.horizontal, Theme.Spacing.xxl)
                } else {
                    ScrollView {
                        LazyVStack(spacing: Theme.Spacing.xl) {
                            ForEach(results) { item in
                                InstalledExtensionRow(item: item, library: library)
                            }
                        }
                        .padding([.horizontal, .bottom], Theme.Spacing.xxl)
                    }
                    .modifier(
                        ExtensionScrollOffset(restore: navigation.installedScrollOffset) {
                            navigation.installedScrollOffset = $0
                        })
                }
            }
        }
    }
}

private struct InstalledExtensionRow: View {
    let item: ExtensionLibrary.Item
    let library: ExtensionLibrary
    @State private var confirming = false
    @State private var removing = false

    private var manifest: ExtensionManifest { item.manifest }

    var body: some View {
        let listing = library.coordinator.storeListing(id: item.id)
        let store = item.bundle.origin == .store
        ExtensionLibraryCard(
            name: manifest.name, version: manifest.version, author: manifest.author,
            commands: manifest.commands,
            isEnabled: item.record.isEnabled, isPinned: store && listing.isPinned,
            message: store ? listing.message : nil
        ) {
            IconTile(item.bundle.icon())
        } actions: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) {
                    if store { ExtensionStoreAction(id: item.id, listing: listing, library: library) }
                    actions
                }
                VStack(alignment: .trailing, spacing: Theme.Spacing.md) {
                    actions
                    if store { ExtensionStoreAction(id: item.id, listing: listing, library: library) }
                }
            }
        }
        .settingsEnabled(!removing)
        .uninstallConfirmation(item: item, library: library, confirming: $confirming, removing: $removing)
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button {
                library.navigation.select(.extensions, revealing: .installed(ExtensionPage(id: item.id)))
            } label: {
                Label("Manage", systemImage: "slider.horizontal.3")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: Theme.Size.settingsControlHeight)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Manage \(manifest.name)")
            Divider().frame(height: Theme.Size.storeAccessory)
            moreActions
        }
        .buttonStyle(.plain)
        .fixedSize()
        .background(.quinary, in: .rect(cornerRadius: Theme.Radius.barControl))
    }

    private var moreActions: some View {
        Menu {
            if library.catalog?.listing(for: item.id) != nil {
                Button("View in Store", systemImage: SettingsTab.extensionStore.systemImage) {
                    library.navigation.showStoreListing(id: item.id)
                }
            }
            if library.catalog?.revokes(item.bundle) != true {
                if item.record.isEnabled {
                    Button("Disable", systemImage: "pause.circle") { setEnabled(false) }
                } else {
                    Button("Enable", systemImage: "play.circle") { setEnabled(true) }
                }
            }
            Divider()
            Button(role: .destructive) {
                confirming = true
            } label: {
                Label {
                    Text("Uninstall").foregroundStyle(Theme.Colors.destructive)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.body.bold())
                .frame(width: Theme.Size.settingsControlHeight, height: Theme.Size.settingsControlHeight)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .accessibilityLabel("More actions for \(manifest.name)")
        .help("More actions")
    }

    private func setEnabled(_ enabled: Bool) {
        library.apply(.setEnabled(id: item.id, enabled: enabled))
    }
}

#if DEBUG
    struct ExtensionDeveloperModeView: View {
        @Environment(AppSettings.self) private var settings
        @Environment(SettingsNavigationState.self) private var navigation

        var body: some View {
            Form {
                if !settings.extensionsEnabled {
                    Button("Extension Store") { navigation.showStoreSection(.preferences) }
                }
                ExtensionDeveloperModeSection()
            }
            .formStyle(.grouped)
        }
    }

    private struct ExtensionDeveloperModeSection: View {
        @Environment(AppSettings.self) private var settings

        var body: some View {
            @Bindable var settings = settings
            Section {
                Toggle(isOn: $settings.extensionDeveloperMode) {
                    Text(verbatim: "Run bundles from the developer folder")
                }
                LabeledContent {
                    Button {
                        showFolder()
                    } label: {
                        Text("Show in Finder")
                    }
                } label: {
                    Text(verbatim: ExtensionBundle.developerFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } header: {
                Text("Developer Mode")
            } footer: {
                Text(
                    verbatim: """
                        Packed .tcext bundles here, or symlinks to them, run without the Store or a \
                        signature check.
                        """)
            }
            .settingsEnabled(settings.extensionsEnabled)

            if settings.extensionsEnabled, settings.extensionDeveloperMode {
                Section {
                    ExtensionDeveloperLogsView()
                } header: {
                    Text(verbatim: "Live Logs")
                }
            }
        }

        private func showFolder() {
            let folder = ExtensionBundle.developerFolder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        }
    }

    private struct ExtensionDeveloperLogsView: View {
        @Environment(ExtensionCoordinator.self) private var coordinator
        @State private var selectedID: String?

        private var bundles: [ExtensionBundle] {
            coordinator.bundles.values.filter { $0.origin == .developer }.sorted {
                $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending
            }
        }

        var body: some View {
            let bundles = bundles
            if let selected = bundles.first(where: { $0.id == selectedID }) ?? bundles.first {
                Picker(selection: Binding(get: { selected.id }, set: { selectedID = $0 })) {
                    ForEach(bundles, id: \.id) { bundle in
                        Text(verbatim: bundle.manifest.name).tag(bundle.id)
                    }
                } label: {
                    Text(verbatim: "Extension")
                }
                ExtensionDeveloperLogOutput(extensionID: selected.id)
                    .id(selected.id)
            } else {
                Text(verbatim: "Add a local extension to view its logs.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private struct ExtensionDeveloperLogOutput: View {
        let extensionID: String
        @Environment(MainAppLink.self) private var mainApp
        @State private var log: ExtensionDeveloperLog?

        var body: some View {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let log {
                    Text(verbatim: log.commandTitle)
                        .font(.subheadline.weight(.medium))
                    if log.output.isEmpty {
                        Text(verbatim: "Waiting for output…")
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            Text(verbatim: log.output)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .defaultScrollAnchor(.bottom)
                        .defaultScrollAnchor(.topLeading, for: .alignment)
                        .frame(height: Theme.Size.developerLogHeight)
                    }
                } else {
                    Text(verbatim: "Run a command from this extension to see its logs.")
                        .foregroundStyle(.secondary)
                }
            }
            .task { await follow() }
        }

        private func follow() async {
            do {
                while !Task.isCancelled {
                    let latest = try await mainApp.extensionLog(for: extensionID)
                    if latest != log { log = latest }
                    try await Task.sleep(for: .milliseconds(250))
                }
            } catch {
                if !Task.isCancelled { log = nil }
            }
        }
    }
#endif
