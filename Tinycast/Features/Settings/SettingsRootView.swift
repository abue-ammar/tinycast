import SwiftUI

/// A SwiftUI split, not `NSSplitViewController`: only its sidebar gives `.searchable` a soft edge.
struct SettingsRootView: View {
    @Environment(SettingsNavigationState.self) private var navigation
    @Environment(ExtensionCoordinator.self) private var extensions
    @Environment(AppSettings.self) private var settings

    private var managedName: String? {
        guard let page = navigation.extensionPage, settings.extensionsEnabled else { return nil }
        return extensions.bundles[page.id]?.manifest.name
    }

    var body: some View {
        NavigationSplitView {
            SettingsSidebarView()
                // Ahead of the width: applied after it, the column shrinks to AppKit's default.
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(
                    min: Theme.Size.settingsSidebar, ideal: Theme.Size.settingsSidebar,
                    max: Theme.Size.settingsSidebar)
        } detail: {
            SettingsDetailView()
                .frame(minWidth: Theme.Size.settingsDetailMinimum)
        }
        .navigationTitle(managedName ?? navigation.tab.sidebarTab.title)
        .alert(
            navigation.extensionFailure ?? "",
            isPresented: Binding(
                get: { navigation.extensionFailure != nil },
                set: { if !$0 { navigation.extensionFailure = nil } })
        ) {}
        .toolbar {
            ToolbarItem(placement: .navigation) {
                ControlGroup {
                    Button("Back", systemImage: "chevron.backward") { navigation.goBack() }
                        .disabled(!navigation.canGoBack)
                    Button("Forward", systemImage: "chevron.forward") { navigation.goForward() }
                        .disabled(!navigation.canGoForward)
                }
                .controlGroupStyle(.navigation)
            }
        }
    }
}
