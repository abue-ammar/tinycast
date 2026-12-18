import Foundation
import Security

struct KeychainSecretStore: Sendable {
    enum StoreError: Error {
        case invalidEncoding
        case keychain(OSStatus)
    }

    private let service: String

    /// Every scope the app stores under, named here so the whole keychain surface is one list.
    static let aiAPIKeys = KeychainSecretStore(scope: "ai-api-keys")
    static let aiRequestHeaders = KeychainSecretStore(scope: "ai-request-headers")
    static let mcpSecrets = KeychainSecretStore(scope: "mcp-secrets")
    static let installedAIEnvironment = KeychainSecretStore(scope: "installed-ai-environment")
    static let extensionSecrets = KeychainSecretStore(scope: "extension-secrets")

    init(scope: String, bundleIdentifier: String? = Bundle.main.bundleIdentifier) {
        service = "\(bundleIdentifier ?? "com.abueammar.tinycast").\(scope)"
    }

    private init(service: String) { self.service = service }

    func scoped(to suffix: String) -> KeychainSecretStore {
        KeychainSecretStore(service: "\(service).\(suffix)")
    }

    func secret(for account: String) throws -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            query(for: account, returningData: true) as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
        guard let data = result as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw StoreError.invalidEncoding
        }
        return secret
    }

    /// Presence check without `kSecReturn*`, so no secret bytes are materialized.
    func hasSecret(for account: String) throws -> Bool {
        let status = SecItemCopyMatching(
            query(for: account, returningData: false) as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
        return true
    }

    func setSecret(_ secret: String, for account: String) throws {
        guard let data = secret.data(using: .utf8) else { throw StoreError.invalidEncoding }
        let lookup = query(for: account, returningData: false)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(lookup as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var addition = lookup
            addition[kSecValueData as String] = data
            let addStatus = SecItemAdd(addition as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw StoreError.keychain(addStatus) }
        } else if status != errSecSuccess {
            throw StoreError.keychain(status)
        }
    }

    func removeSecret(for account: String) throws {
        let status = SecItemDelete(query(for: account, returningData: false) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StoreError.keychain(status)
        }
    }

    func removeAllSecrets() throws {
        var query = serviceQuery
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StoreError.keychain(status)
        }
    }

    /// One JSON item per account; a failed read throws, a garbled item reads as none.
    func values(for account: String) throws -> [String: String] {
        guard let stored = try secret(for: account) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: Data(stored.utf8))) ?? [:]
    }

    func setValues(_ values: [String: String], for account: String) throws {
        guard !values.isEmpty else { return try removeSecret(for: account) }
        guard let encoded = String(bytes: try JSONEncoder().encode(values), encoding: .utf8) else {
            throw StoreError.invalidEncoding
        }
        try setSecret(encoded, for: account)
    }

    private var serviceQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
    }

    private func query(for account: String, returningData: Bool) -> [String: Any] {
        var query = serviceQuery
        query[kSecAttrAccount as String] = account
        if returningData {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
        }
        return query
    }
}
