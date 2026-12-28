import SwiftUI

struct ExtensionCommandsSection: View {
    let item: ExtensionLibrary.Item
    @Environment(SettingsNavigationState.self) private var navigation

    var body: some View {
        Section("Commands") {
            ForEach(item.manifest.commands, id: \.name) { command in
                let page = ExtensionPage(id: item.id, command: command.name)
                LauncherItemRow(
                    entry: AppEntry(item.bundle, command: command),
                    searchTarget: .installed(page),
                    configure: command.hasSettings ? { openPreferences(for: command.name) } : nil)
            }
        }
        .settingsEnabled(item.record.isEnabled)
    }

    private func openPreferences(for command: String) {
        let page = ExtensionPage(id: item.id, section: .preferences, command: command)
        navigation.select(.extensions, revealing: .installed(page))
    }
}
