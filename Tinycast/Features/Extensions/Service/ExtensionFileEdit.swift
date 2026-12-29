import Foundation

nonisolated struct ExtensionFileEdit: Sendable {
    typealias Failure = ExtensionWire.HostCallError
    private typealias Identity = ExtensionFileBookmark.Identity
    let operation: ExtensionWire.FileEdit
    let folder: URL
    let names: [String]
    let newName: String?
    private let source: Identity
    private let items: [Identity]

    var deletionTargets: [(name: String, isFolder: Bool)] {
        zip(names, items).map { ($0, $1.isFolder) }
    }

    @concurrent static func prepare(
        _ operation: ExtensionWire.FileEdit, in folder: URL, names: [String], newName: String?
    ) async throws -> Self {
        guard !names.isEmpty, Set(names).count == names.count,
            names.allSatisfy(ExtensionFileBookmark.isFilename)
        else { throw Failure.fileUnavailable }
        if operation == .rename {
            guard names.count == 1, let newName, ExtensionFileBookmark.isFilename(newName),
                !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                newName != names.first
            else { throw Failure.fileUnavailable }
        } else if newName != nil {
            throw Failure.fileUnavailable
        }
        // A replacement file must never inherit approval given to the original.
        let source = try identity(folder)
        guard source.isFolder else { throw Failure.fileUnavailable }
        let items = try names.map { name in
            try Task.checkCancellation()
            return try identity(folder.appending(component: name))
        }
        return Self(
            operation: operation, folder: folder, names: names, newName: newName,
            source: source, items: items)
    }

    private static func identity(_ url: URL) throws -> Identity {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
        guard info.st_mode & S_IFMT != S_IFLNK else { throw Failure.fileUnavailable }
        return try Identity(url)
    }

    @concurrent func apply(
        destination: URL?, destinationID: ExtensionFileBookmark.Identity?
    ) async throws
        -> [Failure?]
    {
        try Task.checkCancellation()
        var results: [Failure?] = []
        for (name, expected) in zip(names, items) {
            try Task.checkCancellation()
            do {
                let url = folder.appending(component: name)
                guard try Self.identity(folder) == source, try Self.identity(url) == expected else {
                    throw Failure.fileUnavailable
                }
                switch operation {
                case .rename:
                    guard let newName else { throw Failure.fileUnavailable }
                    try Self.move(url, to: folder.appending(component: newName))
                case .move:
                    guard let destination, let destinationID, destinationID.isFolder,
                        destinationID != source, try Self.identity(destination) == destinationID,
                        !destination.pathComponents.starts(with: url.pathComponents)
                    else { throw Failure.fileUnavailable }
                    try Self.move(url, to: destination.appending(component: name))
                case .trash:
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                case .deletePermanently:
                    try FileManager.default.removeItem(at: url)
                }
                results.append(nil)
            } catch let failure as Failure {
                results.append(failure)
            } catch CocoaError.fileWriteFileExists {
                results.append(.destinationExists)
            } catch CocoaError.fileWriteNoPermission {
                results.append(.fileAccessDenied)
            } catch {
                results.append(.failure(message: "Tinycast couldn't change the selected item."))
            }
        }
        return results
    }

    private static func move(_ url: URL, to destination: URL) throws {
        if renamex_np(url.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return }
        let code = errno
        guard code == EXDEV else { throw ExtensionFileBookmark.accessError(code) }
        // FileManager handles copying between volumes and refuses an existing destination.
        try FileManager.default.moveItem(at: url, to: destination)
    }
}
