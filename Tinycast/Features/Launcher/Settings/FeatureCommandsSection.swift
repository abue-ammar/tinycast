import SwiftUI

struct FeatureCommandsSection: View {
    let owner: SettingsTab
    let anchor: SettingsAnchor
    /// Commands the pane draws elsewhere; excluded here rather than listed there, so a command
    /// added to `ownedCommands` later still shows up without a second edit.
    var excluding: Set<CommandID> = []

    var body: some View {
        Section {
            ForEach(CommandCatalog.entries(ownedBy: owner)) { entry in
                if !excluding.contains(where: { $0.rawValue == entry.id }) {
                    LauncherItemRow(entry: entry)
                }
            }
        } header: {
            SettingsSectionHeader(anchor)
        }
    }
}
