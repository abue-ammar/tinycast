import SwiftUI

/// What an extension's page starts from, read as it opens.
struct ExtensionPage: Identifiable {
    let item: ExtensionLibrary.Item
    let secrets: [String: String]

    var id: String { item.id }
}

/// One extension's settings: what it uses, its preferences and its switches.
struct ExtensionPageView: View {
    @Environment(\.settingsEditorDismiss) private var dismiss
    let page: ExtensionPage
    let library: ExtensionLibrary
    let onUninstall: () -> Void

    @State private var record: ExtensionRecord
    @State private var secrets: [String: String]
    @State private var saving = false
    @State private var failure: String?

    init(page: ExtensionPage, library: ExtensionLibrary, onUninstall: @escaping () -> Void) {
        self.page = page
        self.library = library
        self.onUninstall = onUninstall
        _record = State(initialValue: page.item.record)
        _secrets = State(initialValue: page.secrets)
    }

    private var manifest: ExtensionManifest { page.item.manifest }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                ExtensionAboutSection(manifest: manifest)
                if !manifest.preferences.isEmpty {
                    ExtensionPreferencesSection(
                        preferences: manifest.preferences, record: $record, secrets: $secrets)
                }
                ExtensionSwitchesSection(commands: manifest.commands, record: $record)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Divider()
            footer
        }
        .frame(width: 560, height: 560)
        .settingsEditorPanelSurface()
        .task(id: saving) {
            guard saving else { return }
            await save()
            saving = false
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.lg) {
            EntryIconView(source: page.item.bundle.icon)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: manifest.name)
                    .font(Theme.Typography.panelTitle)
                Text(verbatim: manifest.description)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.dialogInset)
        .padding(.top, Theme.Spacing.dialogInset)
        .padding(.bottom, Theme.Spacing.xl)
    }

    private var footer: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button("Uninstall", role: .destructive) {
                dismiss()
                onUninstall()
            }
            .buttonStyle(.modalAction(.destructive, fillsWidth: false))
            if let failure {
                Text(failure).foregroundStyle(.orange)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(.modalAction(.cancel))
                .keyboardShortcut(.cancelAction)
            Button("Save") { saving = true }
                .disabled(saving)
                .buttonStyle(.modalAction(.primary))
                .keyboardShortcut(.defaultAction)
        }
        .padding(Theme.Spacing.dialogInset)
    }

    private func save() async {
        do {
            try await library.save(record, secrets: secrets, for: page.id)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            failure = String(localized: "The settings couldn't be saved.")
        }
    }
}

private struct ExtensionAboutSection: View {
    @Environment(\.settingsEditorDismiss) private var dismiss
    @Environment(SettingsNavigationState.self) private var navigation
    let manifest: ExtensionManifest

    var body: some View {
        Section("About") {
            LabeledContent("Author") { Text(verbatim: manifest.author.name) }
            LabeledContent("Version") { Text(verbatim: manifest.version) }
            LabeledContent("Permissions") {
                VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                    let targets = manifest.automationTargets ?? []
                    if manifest.permissions.isEmpty && targets.isEmpty { Text("None") }
                    ForEach(manifest.permissions, id: \.self) { Text($0.title) }
                    ForEach(targets, id: \.self) { bundleID in
                        Text("Automation for \(bundleID)")
                    }
                }
            }
            if manifest.permissions.contains(where: \.needsAccessibility),
                !Permissions.isAccessibilityTrusted()
            {
                LabeledContent {
                    Button("Open Permissions Settings") {
                        dismiss()
                        navigation.select(.permissions)
                    }
                } label: {
                    Label("Needs Accessibility", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

private struct ExtensionPreferencesSection: View {
    let preferences: [ExtensionManifest.Preference]
    @Binding var record: ExtensionRecord
    @Binding var secrets: [String: String]

    var body: some View {
        Section("Preferences") {
            ForEach(preferences, id: \.name) { preference in
                if preference.kind == .checkbox {
                    Toggle(preference.title, isOn: $record[isOn: preference.name])
                } else {
                    LabeledContent(preference.title) {
                        field(for: preference)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func secret(_ name: String) -> Binding<String> {
        Binding(get: { secrets[name] ?? "" }, set: { secrets[name] = $0 })
    }

    @ViewBuilder
    private func field(for preference: ExtensionManifest.Preference) -> some View {
        let prompt = preference.isRequired ? Text("Required") : nil
        switch preference.kind {
        case .text:
            TextField(preference.title, text: $record[text: preference.name], prompt: prompt)
                .settingsEditorTextField()
        case .secret:
            RevealableSecureField(
                title: preference.title, text: secret(preference.name), prompt: prompt
            )
            .settingsEditorTextField()
        case .dropdown(let options):
            Picker(preference.title, selection: $record[text: preference.name]) {
                Text("None").tag("")
                ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
            }
        case .checkbox:
            EmptyView()
        }
    }
}

private struct ExtensionSwitchesSection: View {
    let commands: [ExtensionManifest.Command]
    @Binding var record: ExtensionRecord

    var body: some View {
        Section {
            // One loop, so a menu bar command's two switches never share an identity.
            ForEach(commands.filter { $0.mode == .menuBar || $0.interval != nil }, id: \.name) { command in
                if command.mode == .menuBar {
                    Toggle(
                        "Show \(command.title) in the menu bar", isOn: $record[showsInMenuBar: command.name])
                }
                if command.interval != nil {
                    Toggle(
                        "Refresh \(command.title) in the background",
                        isOn: $record[refreshes: command.name, mode: command.mode]
                    )
                    .disabled(command.mode == .menuBar && !record[showsInMenuBar: command.name])
                }
            }
            Toggle("Don't Update", isOn: $record.isPinned)
        }
    }
}
