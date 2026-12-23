import Foundation

@MainActor
protocol FileSyncSource: SyncSource {
    var directory: URL { get }
    var syncState: CloudSyncStateStore { get }
    func fileVersions() async -> [String: String]?
    func fileData(for key: String) async -> Data?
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
        if let previous = ledger.folderIDs[id.rawValue] {
            return previous == identity ? versions : nil
        }

        // Older ledgers have no folder ID. Require a known file before trusting their first scan.
        if ledger.entries.values.contains(where: { $0.source == id && $0.version != nil }) {
            guard
                versions.keys.contains(where: { ledger.entry(named: id.recordName(for: $0))?.version != nil })
            else { return nil }
        }
        syncState.update { $0.ledger.folderIDs[id.rawValue] = identity }
        return versions
    }

    func payload(for key: String) async -> Data? {
        let folder = directory
        guard SyncFileName.isValid(key), await isCurrentFolder(folder),
            let data = await fileData(for: key),
            await isCurrentFolder(folder)
        else { return nil }
        return data
    }

    func isCurrentFolder(_ folder: URL) async -> Bool {
        guard let identity = await Self.folderID(at: folder) else { return false }
        return !Task.isCancelled && directory == folder
            && syncState.state.ledger.folderIDs[id.rawValue] == identity
    }

    func preserveConflicts(_ names: [String], localOnly: Set<String>) async -> Set<String>? {
        guard !names.isEmpty else { return [] }
        let folder = directory
        let (existing, aliases) = await Self.destinations(for: names, in: folder)
        guard !existing.isEmpty else { return aliases }
        var deferred = aliases
        for (key, local) in existing {
            guard localOnly.contains(local) else {
                deferred.insert(key)
                continue
            }
            guard await isCurrentFolder(folder) else { return nil }
            if await !preserveLocal(local) { deferred.insert(key) }
            guard folder == directory, !Task.isCancelled else { return nil }
        }
        // A preserved copy can now occupy another destination in this same batch.
        let occupied = await Self.destinations(for: names, in: folder)
        deferred.formUnion(occupied.existing.keys)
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

    @concurrent
    private static func destinations(
        for names: [String], in folder: URL
    ) async -> (existing: [String: String], aliases: Set<String>) {
        let volume = try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        var reserved: Set<String> = []
        var aliases: Set<String> = []
        var files: [String: String] = [:]
        for name in names.sorted() where SyncFileName.isValid(name) {
            if volume?.volumeSupportsCaseSensitiveNames != true,
                !reserved.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted
            {
                aliases.insert(name)
                continue
            }
            let url = folder.appending(path: name, directoryHint: .notDirectory)
            do {
                files[name] = try url.resourceValues(forKeys: [.nameKey]).name ?? name
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                files[name] = name
            }
        }
        return (files, aliases)
    }
}
