import Foundation

nonisolated enum ExtensionFileExport {
    @concurrent static func copy(_ stagedName: String, from root: URL, to destination: URL) async throws {
        try Task.checkCancellation()
        let sourceDirectory = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard sourceDirectory >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(sourceDirectory) }
        let source = openat(sourceDirectory, stagedName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard source >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(source) }
        var info = stat()
        guard fstat(source, &info) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
        guard info.st_mode & S_IFMT == S_IFREG else { throw ExtensionWire.HostCallError.fileUnavailable }

        let directory = destination.deletingLastPathComponent().resolvingSymlinksInPath()
        let folder = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard folder >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(folder) }
        let temporary = ".tinycast-export-\(UUID())"
        let output = openat(folder, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard output >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer {
            close(output)
            unlinkat(folder, temporary, 0)
        }
        guard fcopyfile(source, output, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
            throw ExtensionFileBookmark.accessError(errno)
        }
        try Task.checkCancellation()
        guard renameatx_np(folder, temporary, folder, destination.lastPathComponent, UInt32(RENAME_EXCL)) == 0
        else {
            throw ExtensionFileBookmark.accessError(errno)
        }
    }
}
