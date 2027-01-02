import Foundation

/// The Store index read against this build: what installs, what updates, and what must stop.
nonisolated struct ExtensionIndex: Sendable {
    /// One installed extension, as the index decisions need it.
    struct Installed: Sendable, Equatable {
        let id: String
        let version: String
        let api: ExtensionAPIVersion
        let isPinned: Bool
    }

    enum Compatibility: Equatable {
        case supported
        case needsNewerTinycast
        case needsNewerExtension
    }

    enum Status: Sendable, Equatable {
        case current
        case update(ExtensionIndexFile.Entry)
        case pinned(ExtensionIndexFile.Entry)
        case unlisted
        case needsNewerTinycast
        case needsNewerExtension
        case revoked
    }

    let file: ExtensionIndexFile
    private let entries: [String: ExtensionIndexFile.Entry]
    private let unlisted: Set<String>
    private let revoked: [String: Set<String>]
    private let host: ExtensionAPIVersion

    init(_ file: ExtensionIndexFile, host: ExtensionAPIVersion) {
        self.file = file
        entries = Dictionary(file.extensions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        unlisted = Set(file.unlisted)
        revoked = file.revoked.reduce(into: [:]) { $0[$1.id, default: []].formUnion($1.versions) }
        self.host = host
    }

    func canInstall(_ entry: ExtensionIndexFile.Entry) -> Bool {
        entries[entry.id] == entry && !unlisted.contains(entry.id) && host.canRun(entry.api)
            && !isRevoked(entry.id, version: entry.version)
    }

    func entry(for id: String) -> ExtensionIndexFile.Entry? { entries[id] }

    var listings: [ExtensionIndexFile.Entry] {
        file.extensions.filter { listing(for: $0.id) != nil }
    }

    func listing(for id: String) -> ExtensionIndexFile.Entry? {
        guard let entry = entries[id], !unlisted.contains(id), !isRevoked(id, version: entry.version)
        else { return nil }
        return entry
    }

    static func compatibility(of api: ExtensionAPIVersion, with host: ExtensionAPIVersion) -> Compatibility {
        if host.canRun(api) { return .supported }
        return api.major < host.major ? .needsNewerExtension : .needsNewerTinycast
    }

    func compatibility(of installed: Installed) -> Compatibility {
        Self.compatibility(of: installed.api, with: host)
    }

    func status(of installed: Installed) -> Status {
        if isRevoked(installed.id, version: installed.version) { return .revoked }
        let entry = entries[installed.id]
        let newer = entry.flatMap { candidate in
            Self.isVersion(candidate.version, newerThan: installed.version)
                && !isRevoked(candidate.id, version: candidate.version) ? candidate : nil
        }
        if let newer, canInstall(newer) {
            return installed.isPinned ? .pinned(newer) : .update(newer)
        }
        switch compatibility(of: installed) {
        case .needsNewerTinycast: return .needsNewerTinycast
        case .needsNewerExtension: return .needsNewerExtension
        case .supported: break
        }
        if unlisted.contains(installed.id) { return .unlisted }
        guard entry != nil else { return .needsNewerTinycast }
        guard let newer else { return .current }
        return Self.compatibility(of: newer.api, with: host) == .needsNewerExtension
            ? .needsNewerExtension : .needsNewerTinycast
    }

    func updates(for installed: [Installed]) -> [ExtensionIndexFile.Entry] {
        installed.compactMap {
            guard case .update(let entry) = status(of: $0) else { return nil }
            return entry
        }
    }

    func isRevoked(_ id: String, version: String) -> Bool {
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
