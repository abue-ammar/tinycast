import SwiftUI

struct ExtensionPageView: View {
    @Environment(SettingsNavigationState.self) private var navigation
    let page: ExtensionPage
    let item: ExtensionLibrary.Item
    let library: ExtensionLibrary

    @State private var confirmingRemoval = false
    @State private var removing = false
    @State private var removalFailed = false
    @State private var appControl: Permissions.AppControlAccess?

    private var manifest: ExtensionManifest { item.manifest }
    private var record: ExtensionRecord { item.record }

    var body: some View {
        Form {
            Section {
                Toggle(
                    isOn: Binding(
                        get: { record.isEnabled },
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
                            Text(verbatim: manifest.name).fontWeight(.semibold)
                            Text(verbatim: manifest.description)
                                .font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let appControl, let notice = item.appControlNotice(appControl) {
                    SettingsRow(title: notice) {
                        Button("Open Permissions Settings") { navigation.select(.permissions) }
                    }
                }
            }
            .id(SettingsTarget.installed(ExtensionPage(id: item.id)))

            ExtensionCommandsSection(item: item)
            preferences
            about
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.extensions)
        .releasesFocusOnOutsideClick()
        .settingsEnabled(!removing)
        .task {
            guard manifest.permissions.contains(where: \.needsAccessibility) else { return }
            while !Task.isCancelled {
                appControl = Permissions.appControlAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .confirmationDialog("Uninstall \(manifest.name)?", isPresented: $confirmingRemoval) {
            Button("Uninstall", role: .destructive, action: uninstall)
        } message: {
            Text("The extension and its data move to the Trash. Its settings and shortcuts are deleted.")
        }
        .alert("\(manifest.name) couldn't be uninstalled.", isPresented: $removalFailed) {}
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
                LabeledContent("Author") { Text(verbatim: manifest.author.name) }
                LabeledContent("Version") { Text(verbatim: manifest.version) }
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
            Section("Permissions") {
                let targets = manifest.automationTargets ?? []
                if manifest.permissions.isEmpty && targets.isEmpty { Text("None") }
                ForEach(manifest.permissions, id: \.self) { Text($0.title) }
                ForEach(targets, id: \.self) { bundleID in Text("Automation for \(bundleID)") }
            }
            Section {
                Button("Uninstall", role: .destructive) { confirmingRemoval = true }
            }
        }
    }

    private func edit(_ change: ExtensionEdit) {
        library.apply(.edit(id: item.id, change: change))
    }

    private func uninstall() {
        removing = true
        library.apply(.uninstall(id: item.id)) { success in
            removing = false
            if success { navigation.removedExtension(item.id) } else { removalFailed = true }
        }
    }
}
