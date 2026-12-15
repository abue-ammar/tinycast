import SwiftUI

struct WindowManagementSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var editor: WindowLayoutEditRequest?
    @State private var pendingDeletion: WindowLayout?
    @State private var customSizeEdit: CustomWindowSizeEditRequest?
    @State private var chosenPreset: WindowShortcutPreset?

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureSwitchSection(
                anchor: .windowManagementWindowManagement,
                enableTitle: "Enable window management",
                enableSubtitle:
                    "Moves the last window you used. Requires “\(Permissions.appControlName)”.",
                isEnabled: $settings.windowManagementEnabled,
                showsInLauncher: $settings.windowManagementShowInLauncher,
                showsIcon: true,
                showsHeader: false)

            Group {
                options
                WindowLayoutsSection(
                    onEdit: { editor = WindowLayoutEditRequest(layout: $0) },
                    onDelete: { pendingDeletion = $0 })
                RoomsSection()
                FeatureCommandsSection(
                    owner: .windowManagement, anchor: .windowManagementLayoutCommands)
                CustomWindowSizesSection(onEdit: {
                    customSizeEdit = CustomWindowSizeEditRequest(size: $0)
                })
                commands
            }
            .settingsEnabled(settings.windowManagementEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.windowManagement)
        .settingsEditorPanel(item: $editor) { request in
            WindowLayoutEditorPanel(request: request)
        }
        .onChange(of: core.pendingWindowLayoutEdit?.id, initial: true) { _, _ in
            guard let request = core.pendingWindowLayoutEdit else { return }
            editor = request
            core.pendingWindowLayoutEdit = nil
        }
        .settingsEditorPanel(item: $customSizeEdit) { request in
            CustomWindowSizeEditorPanel(request: request)
        }
        .alert(item: $pendingDeletion) { layout in
            Alert(
                title: Text("Delete \u{201C}\(layout.name)\u{201D}?"),
                message: Text("Its global shortcut and launcher references go with it."),
                primaryButton: .destructive(Text("Delete")) {
                    mainApp.send(.deleteWindowLayout(layout.id))
                },
                secondaryButton: .cancel())
        }
    }

    private var options: some View {
        @Bindable var settings = settings
        return Section {
            Picker(selection: $settings.windowCycle) {
                ForEach(WindowCycle.allCases) { cycle in
                    Text(cycle.title).tag(cycle)
                }
            } label: {
                SettingsRowTitle(.windowManagementOptions, "Cycling")
                Text(settings.windowCycle.detail)
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("\(settings.windowGap) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Stepper(
                        "Gap between windows", value: $settings.windowGap,
                        in: WindowPlacementEngine.gapRange, step: 2
                    )
                    .labelsHidden()
                }
            } label: {
                SettingsRowTitle(.windowManagementOptions, "Gap between windows")
                Text("Between tiled windows and screen edges.")
            }

            Toggle(isOn: $settings.windowWrapsDisplays) {
                SettingsRowTitle(.windowManagementOptions, "Wrap around displays")
                Text("Moving past the last display returns to the first.")
            }

            Toggle(isOn: $settings.windowKeepsProportions) {
                SettingsRowTitle(.windowManagementOptions, "Keep aspect ratio")
                Text("Off keeps a window's size when it moves to another display.")
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Picker("Shortcut preset", selection: $chosenPreset) {
                        Text("Choose…").tag(WindowShortcutPreset?.none)
                        ForEach(WindowShortcutPreset.allCases) { preset in
                            Text(preset.title).tag(Optional(preset))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button("Apply") {
                        guard let chosenPreset else { return }
                        Task { await core.windowShortcutPresetCoordinator.apply(chosenPreset) }
                    }
                    // Live bindings decide, so one edit to an applied preset re-enables it.
                    .disabled(
                        chosenPreset == nil
                            || chosenPreset == core.windowShortcutPresetCoordinator.matchingPreset)
                }
            } label: {
                SettingsRowTitle(.windowManagementOptions, "Shortcut preset")
                Text("Fills in another app's shortcuts. Others stay as they are.")
            }
        } header: {
            SettingsSectionHeader(.windowManagementOptions)
        }
    }

    /// One section per catalog group, so the sidebar's own grouping carries the headings.
    private var commands: some View {
        ForEach(WindowCommandCatalog.grouped(), id: \.group) { section in
            Section {
                ForEach(section.commands) { command in
                    WindowCommandSettingsRow(
                        command: command, showsInLauncher: settings.windowManagementShowInLauncher)
                }
            } header: {
                Text(section.group.title)
            }
        }
    }
}

private struct WindowCommandSettingsRow: View {
    let command: WindowCommand
    let showsInLauncher: Bool
    @Environment(VisibilityStore.self) private var visibility

    var body: some View {
        let entry = AppEntry(command)
        let isVisible = visibility.isItemVisible(entry)
        SettingsRow(title: command.name) {
            SettingsSymbolTile(symbol: command.sfSymbol, tint: SettingsTab.windowManagement.tint)
        } trailing: {
            // The ranker never sees a hidden entry, so typing here would match nothing.
            AliasField(entry: entry)
                .settingsEnabled(showsInLauncher && isVisible)

            ShortcutRecorder(action: .windowCommand(id: command.id))

            Toggle(
                "", isOn: Binding(get: { isVisible }, set: { visibility.setItemVisible($0, for: entry) })
            )
            .labelsHidden()
            .toggleStyle(.checkbox)
            .launcherVisibilityHelp()
            .accessibilityLabel("Show \(command.name) in launcher")
        }
    }
}
