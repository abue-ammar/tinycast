import Foundation

@MainActor
protocol FileSyncSource: SyncSource {
    var directory: URL { get }
    var syncState: CloudSyncStateStore { get }
    func fileVersions() async -> [String: String]?
    func preserveLocal(_ key: String) async -> Bool
}

extension FileSyncSource {
    func snapshot() async -> [String: String]? {
        let folder = directory
        guard let versions = await fileVersions(),
            let identity = await Self.folderID(at: folder),
            folder == directory, !Task.isCancelled
        else { return nil }
        let ledger = syncState.state.ledger
        let previous = ledger.folderIDs[id.rawValue]
        if previous == identity { return versions }

        // Older ledgers have no folder ID. Require a known file before trusting their first scan.
        if ledger.entries.values.contains(where: { $0.source == id && $0.version != nil }) {
            guard previous == nil,
                versions.keys.contains(where: { ledger.entry(named: id.recordName(for: $0))?.version != nil })
            else { return nil }
        }
        syncState.update { $0.ledger.folderIDs[id.rawValue] = identity }
        return versions
    }

    /// Returns the incoming names that must wait because their local copy could not be saved.
    func preserveConflicts(_ names: [String], unrecorded: Set<String>) async -> Set<String> {
        guard !names.isEmpty else { return [] }
        let folder = directory
        let existing = await Self.existingFiles(named: names, in: folder)
        guard folder == directory, !Task.isCancelled else { return Set(names) }
        guard !existing.isEmpty else { return [] }
        var deferred: Set<String> = []
        for (key, local) in existing {
            guard unrecorded.contains(local), await preserveLocal(local) else {
                deferred.insert(key)
                continue
            }
            guard folder == directory, !Task.isCancelled else { return Set(names) }
        }
        // A preserved copy can now occupy another destination in this same batch.
        let occupied = await Self.existingFiles(named: names, in: folder)
        guard folder == directory, !Task.isCancelled else { return Set(names) }
        deferred.formUnion(occupied.keys)
        return deferred
    }

    @concurrent
    private static func folderID(at folder: URL) async -> String? {
        let url = folder.resolvingSymlinksInPath()
        guard let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .fileIdentifierKey]),
            let file = values.fileIdentifier
        else { return nil }
        return "\(values.volumeUUIDString ?? ""):\(file)"
    }

    // Ask the volume which spelling the incoming path resolves to, including case-only aliases.
    @concurrent
    private static func existingFiles(named names: [String], in folder: URL) async -> [String: String] {
        var files: [String: String] = [:]
        for name in names where SyncFileName.isValid(name) {
            let url = folder.appending(path: name, directoryHint: .notDirectory)
            do {
                files[name] = try url.resourceValues(forKeys: [.nameKey]).name ?? name
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                files[name] = name
            }
        }
        return files
    }
}
