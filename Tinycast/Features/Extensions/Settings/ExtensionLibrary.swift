import Foundation

/// The installed extensions as Settings shows them, and the changes it asks of the main app.
@MainActor
struct ExtensionLibrary {
    struct Item: Identifiable {
        let bundle: ExtensionBundle
        let record: ExtensionRecord

        var id: String { bundle.id }
        var manifest: ExtensionManifest { bundle.manifest }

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

    /// Empty until the main app has sent the records.
    var items: [Item] {
        guard let records = mainApp.status.extensions else { return [] }
        return coordinator.bundles.values
            .map { Item(bundle: $0, record: records[$0.id] ?? ExtensionRecord()) }
            .sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
    }

    /// Read from the Keychain, which Settings shares with the main app.
    func secrets(of item: Item) throws -> [String: String] {
        guard item.manifest.hasSecrets else { return [:] }
        return try KeychainSecretStore.extensionSecrets.values(for: item.id)
    }

    func save(_ record: ExtensionRecord, secrets: [String: String], for id: String) async throws {
        try await mainApp.callExtensions(.save(id: id, record: record, secrets: secrets))
    }

    func uninstall(_ id: String) async throws {
        try await mainApp.callExtensions(.uninstall(id: id))
        coordinator.refresh()
    }
}
