import Foundation

/// The Store index read against this build: what installs, what updates, and what must stop.
nonisolated struct ExtensionIndex: Sendable {
    /// One installed extension, as the index decisions need it.
    struct Installed: Sendable, Equatable {
        let id: String
        let version: String
        let isPinned: Bool
    }

    enum Status: Sendable, Equatable {
        case current
        case update(ExtensionIndexFile.Entry)
        case pinned(ExtensionIndexFile.Entry)
        case unlisted
        case needsNewerTinycast
        case revoked
    }

    private let entries: [String: ExtensionIndexFile.Entry]
    private let unlisted: Set<String>
    private let revoked: [String: Set<String>]
    private let host: ExtensionAPIVersion

    init(_ file: ExtensionIndexFile, host: ExtensionAPIVersion) {
        entries = Dictionary(file.extensions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        unlisted = Set(file.unlisted)
        revoked = file.revoked.reduce(into: [:]) { $0[$1.id, default: []].formUnion($1.versions) }
        self.host = host
    }

    func canInstall(_ entry: ExtensionIndexFile.Entry) -> Bool {
        !unlisted.contains(entry.id) && host.canRun(entry.api) && !isRevoked(entry.id, version: entry.version)
    }

    func status(of installed: Installed) -> Status {
        if isRevoked(installed.id, version: installed.version) { return .revoked }
        if unlisted.contains(installed.id) { return .unlisted }
        guard let entry = entries[installed.id] else { return .needsNewerTinycast }
        guard Self.isVersion(entry.version, newerThan: installed.version),
            !isRevoked(entry.id, version: entry.version)
        else { return .current }
        guard host.canRun(entry.api) else { return .needsNewerTinycast }
        return installed.isPinned ? .pinned(entry) : .update(entry)
    }

    func updates(for installed: [Installed]) -> [ExtensionIndexFile.Entry] {
        installed.compactMap {
            guard case .update(let entry) = status(of: $0) else { return nil }
            return entry
        }
    }

    private func isRevoked(_ id: String, version: String) -> Bool {
        revoked[id]?.contains(version) == true
    }

    /// `x.y.z` compared part by part as numbers, so 1.10.0 is newer than 1.9.0.
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let candidateParts = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let currentParts = current.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(candidateParts.count, currentParts.count)
        let padded = { (parts: [Int]) in parts + Array(repeating: 0, count: count - parts.count) }
        return padded(currentParts).lexicographicallyPrecedes(padded(candidateParts))
    }
}
