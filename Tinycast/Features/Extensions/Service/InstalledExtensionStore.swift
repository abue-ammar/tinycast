import Foundation
import OSLog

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

    static func recordsURL(in directory: URL) -> URL {
        let current = directory.appending(path: "extensions.json", directoryHint: .notDirectory)
        #if DEBUG
            let previous = directory.appending(
                path: "installed-extensions.json", directoryHint: .notDirectory)
            let files = FileManager.default
            guard !files.fileExists(atPath: current.path),
                (try? previous.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else { return current }
            do {
                try files.moveItem(at: previous, to: current)
            } catch {
                let logger = Logger(subsystem: "com.tinycast", category: "Extensions")
                logger.error("Moving extension preferences failed: \(error.localizedDescription)")
                return files.fileExists(atPath: current.path) ? current : previous
            }
        #endif
        return current
    }

    init(
        fileURL: URL = InstalledExtensionStore.recordsURL(in: AppPaths.applicationSupport()),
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
