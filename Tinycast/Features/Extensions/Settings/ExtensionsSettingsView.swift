import SwiftUI

struct ExtensionsSettingsView: View {
    #if DEBUG
        @Environment(ExtensionCoordinator.self) private var coordinator
        @Environment(AppSettings.self) private var settings

        var body: some View {
            @Bindable var settings = settings
            return Form {
                Section {
                    Toggle(isOn: $settings.extensionsEnabled) {
                        SettingsFeatureToggleLabel(
                            anchor: .extensionsExtensions, title: "Enable Extensions",
                            subtitle: "Run extension commands from the launcher.")
                    }
                }
                .settingsAnchor(.extensionsExtensions)

                if settings.extensionsEnabled {
                    InstalledExtensionsSection()
                    Section {
                        LauncherItemsList(entries: coordinator.entries, query: "", isEnabled: true)
                    } header: {
                        SettingsSectionHeader(.extensionsCommands)
                    }
                }

                ExtensionDeveloperModeSection()
                    .settingsEnabled(settings.extensionsEnabled)
                if settings.extensionsEnabled, settings.extensionDeveloperMode {
                    Section {
                        ExtensionDeveloperLogsView()
                    } header: {
                        Text(verbatim: "Live Logs")
                    }
                }
            }
            .formStyle(.grouped)
            .settingsScrollTarget(.extensions)
            .releasesFocusOnOutsideClick()
            // Bundles change while Settings sits closed, so the pane reads the manifests fresh.
            .task(id: listingKey) { coordinator.refresh() }
        }

        private var listingKey: [Bool] {
            [settings.extensionsEnabled, settings.extensionDeveloperMode]
        }
    #else
        var body: some View { ExtensionsComingSoon() }
    #endif
}

private struct ExtensionsComingSoon: View {
    var body: some View {
        Form {
            HStack(spacing: 12) {
                IconTile(symbol: SettingsTab.extensions.systemImage, tint: SettingsTab.extensions.tint)
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Coming Soon").font(.headline)
                    Text("You’ll be able to run native extensions from the launcher.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }
        .formStyle(.grouped)
    }
}

#if DEBUG
    /// Debug builds only, so its text stays out of the catalog that Release ships.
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
                        Text(verbatim: "Show in Finder")
                    }
                } label: {
                    Text(verbatim: ExtensionBundle.developerFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } header: {
                Text(verbatim: "Developer Mode")
            } footer: {
                Text(
                    verbatim: """
                        Packed .tcext bundles here, or symlinks to them, run without the Store or a \
                        signature check.
                        """)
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
