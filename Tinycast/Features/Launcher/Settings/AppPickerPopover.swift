import AppKit
import SwiftUI

struct AppPickerPopover: View {
    /// Bundle IDs to leave out — the ones already chosen.
    var excluded: Set<String> = []
    let onSelect: (String) -> Void

    @Environment(AppIndex.self) private var appIndex
    @State private var query = ""

    private var candidates: [AppEntry] {
        (query.isEmpty ? appIndex.apps : appIndex.matches(query))
            .filter { $0.kind == .application }
            .filter { $0.bundleID.map { !excluded.contains($0) } ?? false }
    }

    var body: some View {
        SettingsPickerList(prompt: "Search apps…", query: $query, header: { EmptyView() }) {
            ForEach(candidates) { app in
                SettingsPickerRow(title: app.name) {
                    Image(nsImage: app.icon).resizable()
                } action: {
                    if let id = app.bundleID { onSelect(id) }
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .frame(height: Theme.Size.settingsPickerHeight)
    }
}

/// Bundle ID → something showable: the index, then LaunchServices, then a placeholder.
@MainActor
enum AppPresentation {
    static func resolve(bundleID: String, in appIndex: AppIndex) -> (name: String, icon: NSImage) {
        IconCache.observeStyle()
        if let app = appIndex.apps.first(where: { $0.bundleID == bundleID }) {
            return (app.name, app.icon)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return (url.deletingPathExtension().lastPathComponent, IconCache.icon(forFile: url.path))
        }
        return (bundleID, NSWorkspace.shared.icon(for: .applicationBundle))
    }
}
