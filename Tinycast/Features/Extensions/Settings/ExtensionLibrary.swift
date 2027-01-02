import Foundation

/// The installed extensions as Settings shows them, and the changes it asks of the main app.
@MainActor
struct ExtensionLibrary {
    struct Item: Identifiable {
        let bundle: ExtensionBundle
        let record: ExtensionRecord

        var id: String { bundle.id }
        var manifest: ExtensionManifest { bundle.manifest }

        func matches(_ query: String) -> Bool {
            query.isEmpty || manifest.name.localizedStandardContains(query)
                || ExtensionStoreSearch.matches(manifest.author, query: query)
                || manifest.commands.contains { $0.title.localizedStandardContains(query) }
        }

        func appControlNotice(_ access: Permissions.AppControlAccess) -> String? {
            guard manifest.permissions.contains(where: \.needsAccessibility) else { return nil }
            switch access {
            case .granted: return nil
            case .notGranted: return Permissions.appControlRequired
            case .limited, .unverified: return "\(Permissions.appControlName) · \(access.title.resolved())"
            }
        }
    }

    let coordinator: ExtensionCoordinator
    let mainApp: MainAppLink
    let navigation: SettingsNavigationState

    var catalog: ExtensionIndex? { coordinator.catalog.index }
    var installations: [String: ExtensionInstallation] { mainApp.status.extensionInstallations }

    /// Empty until the main app has sent the records.
    var items: [Item] {
        guard let records = mainApp.status.extensions else { return [] }
        return coordinator.bundles.values
            .map { Item(bundle: $0, record: records[$0.id] ?? ExtensionRecord()) }
            .sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
    }

    @concurrent static func secret(_ key: String, for id: String) async throws -> String {
        try KeychainSecretStore.extensionSecrets.values(for: id)[key] ?? ""
    }

    func apply(_ call: ExtensionCall, completion: @escaping (Bool) -> Void = { _ in }) {
        mainApp.editExtension(call) { outcome in
            if outcome != .success {
                navigation.extensionFailure =
                    switch call {
                    case .refreshCatalog, .checkForUpdates: String(localized: "Couldn't refresh")
                    case .install: String(localized: "Extension unavailable")
                    default: String(localized: "The settings couldn't be saved.")
                    }
            }
            completion(outcome == .success)
        }
    }

    func uninstall(_ manifest: ExtensionManifest, completion: @escaping () -> Void) {
        mainApp.editExtension(.uninstall(id: manifest.id)) { outcome in
            navigation.finishedUninstall(of: manifest, outcome: outcome)
            completion()
        }
    }
}
