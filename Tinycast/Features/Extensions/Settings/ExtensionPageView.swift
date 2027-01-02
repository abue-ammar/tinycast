import SwiftUI

struct ExtensionPageView: View {
    @Environment(SettingsNavigationState.self) private var navigation
    let page: ExtensionPage
    let item: ExtensionLibrary.Item
    let library: ExtensionLibrary

    @State private var confirming = false
    @State private var removing = false
    @State private var appControl: Permissions.AppControlAccess?

    private var manifest: ExtensionManifest { item.manifest }
    private var record: ExtensionRecord { item.record }
    private var revoked: Bool { library.catalog?.revokes(item.bundle) == true }

    var body: some View {
        Form {
            Section {
                Toggle(
                    isOn: Binding(
                        get: { record.isEnabled && !revoked },
                        set: { library.apply(.setEnabled(id: item.id, enabled: $0)) })
                ) {
                    HStack(spacing: Theme.Spacing.lg) {
                        IconTile(item.bundle.icon())
                            .frame(
                                width: SettingsListMetrics.featureIconSize,
                                height: SettingsListMetrics.featureIconSize
                            )
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            HStack(spacing: Theme.Spacing.sm) {
                                Text(verbatim: manifest.name).font(.headline)
                                Text(verbatim: manifest.version).font(.callout).foregroundStyle(.secondary)
                            }
                            StoreByline(author: manifest.author).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .settingsEnabled(!revoked)
                if let appControl, let notice = item.appControlNotice(appControl) {
                    let open = Button("Open Permissions Settings") { navigation.select(.permissions) }
                    ViewThatFits(in: .horizontal) {
                        SettingsRow(title: notice) { open }
                        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                            Text(verbatim: notice).fixedSize(horizontal: false, vertical: true)
                            open
                        }
                    }
                }
            }
            .id(SettingsTarget.installed(ExtensionPage(id: item.id)))

            preferences
            if !manifest.commands.isEmpty {
                ExtensionCommandsSection(item: item)
                    .settingsEnabled(!revoked)
            }
            commandSections
            if item.bundle.origin == .store { updates }
            about
            Section {
                Button("Uninstall", role: .destructive) { confirming = true }
                    .foregroundStyle(Theme.Colors.destructive)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.extensions)
        .releasesFocusOnOutsideClick()
        .settingsEnabled(!removing)
        .uninstallConfirmation(item: item, library: library, confirming: $confirming, removing: $removing)
        .task {
            guard manifest.permissions.contains(where: \.needsAccessibility) else { return }
            while !Task.isCancelled {
                appControl = Permissions.appControlAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var updates: some View {
        let listing = library.coordinator.storeListing(id: item.id)
        return Section("Updates") {
            if let message = listing.message {
                HStack {
                    Text(verbatim: message)
                    Spacer()
                    ExtensionStoreAction(id: item.id, listing: listing, library: library)
                }
            }
            if !revoked {
                Toggle(
                    isOn: Binding(
                        get: { !record.isPinned },
                        set: { library.apply(.setPinned(id: item.id, pinned: !$0)) })
                ) {
                    Text("Automatic updates")
                    Text("Turning this off also excludes this extension from Update All.")
                }
            }
        }
    }

    @ViewBuilder private var preferences: some View {
        if !manifest.preferences.isEmpty {
            Section {
                ExtensionPreferenceFields(item: item, library: library)
            } header: {
                Text("Preferences")
                    .settingsSearchHighlight(.installed(ExtensionPage(id: item.id, section: .preferences)))
            }
        }
    }

    private var commandSections: some View {
        ForEach(manifest.commands.filter(\.hasSettings), id: \.name) { command in
            let target = ExtensionPage(id: item.id, section: .preferences, command: command.name)
            Section {
                commandPreferences(command)
            } header: {
                Text(verbatim: command.title).settingsSearchHighlight(.installed(target))
            }
        }
    }

    @ViewBuilder private func commandPreferences(_ command: ExtensionManifest.Command) -> some View {
        let menu = command.mode == .menuBar
        let shown = record[showsInMenuBar: command.name]
        if menu {
            Toggle(
                "Show in menu bar",
                isOn: Binding(
                    get: { shown },
                    set: { edit(.menuBar(command.name, $0)) }))
        }
        if let interval = command.interval, !menu || shown {
            Toggle(
                isOn: Binding(
                    get: { record[refreshes: command.name, mode: command.mode] },
                    set: { edit(.refresh(command.name, $0)) })
            ) {
                Text("Background refresh")
                Text(Duration.seconds(interval.seconds), format: .units(width: .wide))
            }
        }
        // A search result can reveal a preference without turning on its menu bar item.
        if !menu || shown || (page.command == command.name && page.preference != nil) {
            ExtensionPreferenceFields(item: item, library: library, command: command)
        }
    }

    private var about: some View {
        Group {
            Section {
                LabeledContent("Version") { Text(verbatim: manifest.version) }
                if library.catalog?.listing(for: item.id) != nil {
                    Button("View in Store") { navigation.showStoreListing(id: item.id) }
                }
                #if DEBUG
                    if item.bundle.origin == .developer {
                        LabeledContent("Source") {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([item.bundle.location])
                            }
                        }
                    }
                #endif
            } header: {
                Text("About").settingsSearchHighlight(.installed(ExtensionPage(id: item.id, section: .about)))
            }
            let targets = manifest.automationTargets ?? []
            if !manifest.permissions.isEmpty || !targets.isEmpty {
                Section("Permissions") {
                    ForEach(manifest.permissions, id: \.self) { Text($0.title) }
                    ForEach(targets, id: \.self) { bundleID in Text("Automation for \(bundleID)") }
                }
            }
        }
    }

    private func edit(_ change: ExtensionEdit) {
        library.apply(.edit(id: item.id, change: change))
    }
}

extension View {
    func uninstallConfirmation(
        item: ExtensionLibrary.Item, library: ExtensionLibrary,
        confirming: Binding<Bool>, removing: Binding<Bool>
    ) -> some View {
        confirmationDialog("Uninstall \(item.manifest.name)?", isPresented: confirming) {
            Button("Uninstall", role: .destructive) {
                removing.wrappedValue = true
                library.uninstall(item.manifest) { removing.wrappedValue = false }
            }
        } message: {
            Text(library.coordinator.uninstallWarning(for: item.id))
        }
    }
}
