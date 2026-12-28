import Foundation

/// What the user set for each extension: records in a file, secrets in the Keychain.
@MainActor
@Observable
final class InstalledExtensionStore {
    struct Authorization: Codable {
        let id: UUID
        let configuration: ExtensionWire.Authorization
        var token: MCPOAuth.Token
    }

    private(set) var records: [String: ExtensionRecord]
    private let fileURL: URL
    private let keychain: KeychainSecretStore
    private let selectionsURL: URL
    @ObservationIgnored private lazy var selections: [String: [String: ExtensionFileBookmark]] =
        (try? JSONDecoder().decode(
            [String: [String: ExtensionFileBookmark]].self, from: Data(contentsOf: selectionsURL)))
        ?? [:]

    init(
        fileURL: URL = AppPaths.applicationSupport()
            .appending(path: "extensions.json", directoryHint: .notDirectory),
        keychain: KeychainSecretStore = .extensionSecrets
    ) {
        self.fileURL = fileURL
        self.keychain = keychain
        selectionsURL = fileURL.deletingLastPathComponent().appending(path: "extension-file-selections.json")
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

    /// Returns whether a running command's preference values may have changed.
    func apply(_ change: ExtensionEdit, to manifest: ExtensionManifest) throws -> Bool {
        let id = manifest.id
        let previous = record(for: id)
        var record = previous
        let invalid = CocoaError(.coderInvalidValue)
        func kind(_ key: String) -> ExtensionManifest.Preference.Kind? {
            let parts = key.split(separator: "/", maxSplits: 1)
            if parts.count == 2 {
                let command = manifest.commands.first { $0.name == parts[0] }
                return command?.preferences?.first { $0.name == parts[1] }?.kind
            }
            return manifest.preferences.first { $0.name == key }?.kind
        }

        switch change {
        case .secret(let key, let value):
            guard kind(key) == .secret else { throw invalid }
            var secrets = try secrets(for: manifest)
            guard secrets[key, default: ""] != value else { return false }
            secrets[key] = value
            try save(record, secrets: secrets, for: id)
            return true
        case .text(let key, let value):
            switch kind(key) {
            case .text, .application: break
            case .dropdown(let options) where value.isEmpty || options.contains(value): break
            default: throw invalid
            }
            record[text: key] = value
        case .checkbox(let key, let value):
            guard kind(key) == .checkbox else { throw invalid }
            record[isOn: key] = value
        case .file(let key, let value):
            let type = kind(key)
            guard type == .file || type == .folder,
                value == nil || value?.bookmark.isFolder == (type == .folder)
            else { throw invalid }
            record[file: key] = value
        case .menuBar(let command, let shown):
            guard manifest.commands.contains(where: { $0.name == command && $0.mode == .menuBar })
            else { throw invalid }
            record[showsInMenuBar: command] = shown
        case .refresh(let command, let enabled):
            guard manifest.commands.contains(where: { $0.name == command && $0.interval != nil })
            else { throw invalid }
            record.backgroundRefresh[command] = enabled
        }

        guard record != previous else { return false }
        try save(record, for: id)
        return previous.preferences != record.preferences
            || previous.filePreferences != record.filePreferences
    }

    func save(_ record: ExtensionRecord, secrets: [String: String], for id: String) throws {
        let previous = try keychain.values(for: id)
        let updated = secrets.filter { !$0.value.isEmpty }
        guard previous != updated else { return try save(record, for: id) }
        try keychain.setValues(updated, for: id)
        do {
            try save(record, for: id)
        } catch {
            try keychain.setValues(previous, for: id)
            throw error
        }
    }

    /// Leaves the secrets as they are.
    func save(_ record: ExtensionRecord, for id: String) throws {
        try write(records.merging([id: record]) { $1 })
    }

    func remove(_ id: String) throws {
        if selections[id] != nil { try writeSelections(selections.filter { $0.key != id }) }
        try authorizationKeychain(for: id).removeAllSecrets()
        try keychain.removeSecret(for: id)
        try write(records.filter { $0.key != id })
    }

    func selectedFile(_ name: String, for id: String) -> ExtensionFileBookmark? {
        selections[id]?[name]
    }

    func saveSelectedFile(_ file: ExtensionFileBookmark, named name: String, for id: String) throws {
        var updated = selections
        updated[id, default: [:]][name] = file
        try writeSelections(updated)
    }

    private func writeSelections(_ updated: [String: [String: ExtensionFileBookmark]]) throws {
        try JSONEncoder().encode(updated).write(to: selectionsURL, options: .atomic)
        selections = updated
    }

    func authorization(for account: ExtensionAccountID) throws -> Authorization? {
        guard
            let value = try authorizationKeychain(for: account.extensionID).secret(
                for: account.keychainAccount)
        else { return nil }
        return try JSONDecoder().decode(Authorization.self, from: Data(value.utf8))
    }

    func saveAuthorization(_ authorization: Authorization, for account: ExtensionAccountID) throws {
        let value = String(decoding: try JSONEncoder().encode(authorization), as: UTF8.self)
        try authorizationKeychain(for: account.extensionID).setSecret(value, for: account.keychainAccount)
    }

    func removeAuthorization(for account: ExtensionAccountID) throws {
        try authorizationKeychain(for: account.extensionID).removeSecret(for: account.keychainAccount)
    }

    private func authorizationKeychain(for id: String) -> KeychainSecretStore {
        keychain.scoped(to: "oauth.\(id)")
    }

    private func write(_ updated: [String: ExtensionRecord]) throws {
        try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
        records = updated
    }
}
