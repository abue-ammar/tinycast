import Foundation

/// What the user set for each extension: records in a file, secrets in the Keychain.
@MainActor
@Observable
final class InstalledExtensionStore {
    private(set) var records: [String: ExtensionRecord]
    private let fileURL: URL
    private let keychain: KeychainSecretStore

    init(
        fileURL: URL = AppPaths.applicationSupport()
            .appending(path: "installed-extensions.json", directoryHint: .notDirectory),
        keychain: KeychainSecretStore = .extensionSecrets
    ) {
        self.fileURL = fileURL
        self.keychain = keychain
        records =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode([String: ExtensionRecord].self, from: $0) } ?? [:]
    }

    func record(for id: String) -> ExtensionRecord {
        records[id] ?? ExtensionRecord()
    }

    func secrets(for manifest: ExtensionManifest) throws -> [String: String] {
        guard manifest.hasSecrets else { return [:] }
        return try keychain.values(for: manifest.id)
    }

    func save(_ record: ExtensionRecord, secrets: [String: String], for id: String) throws {
        try keychain.setValues(secrets.filter { !$0.value.isEmpty }, for: id)
        try save(record, for: id)
    }

    /// Leaves the secrets as they are.
    func save(_ record: ExtensionRecord, for id: String) throws {
        try write(records.merging([id: record]) { $1 })
    }

    func remove(_ id: String) throws {
        try keychain.removeSecret(for: id)
        try write(records.filter { $0.key != id })
    }

    private func write(_ updated: [String: ExtensionRecord]) throws {
        try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
        records = updated
    }
}
