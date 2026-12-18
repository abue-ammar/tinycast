import Foundation

nonisolated enum ExtensionStagedFile {
    struct Stamp: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            modifiedSeconds = info.st_mtimespec.tv_sec
            modifiedNanoseconds = info.st_mtimespec.tv_nsec
            changedSeconds = info.st_ctimespec.tv_sec
            changedNanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    static func withFile<Result>(
        _ path: String, in root: URL, _ use: (Int32, stat) throws -> Result
    ) throws -> Result {
        let names = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard root.isFileURL, let name = names.last, names.allSatisfy(ExtensionFileBookmark.isFilename)
        else { throw ExtensionWire.HostCallError.fileUnavailable }

        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var directory = open(root.path, flags)
        guard directory >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(directory) }
        for component in names.dropLast() {
            let child = openat(directory, component, flags)
            guard child >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
            close(directory)
            directory = child
        }

        let file = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
        guard info.st_mode & S_IFMT == S_IFREG else { throw ExtensionWire.HostCallError.fileUnavailable }
        return try use(file, info)
    }

    static func read(_ path: String, in root: URL, maximumBytes: Int) throws -> Data {
        try withFile(path, in: root) { file, info in
            try read(file, size: info.st_size, maximumBytes: maximumBytes)
        }
    }

    static func read(_ file: Int32, size: off_t, maximumBytes: Int) throws -> Data {
        let tooLarge = ExtensionWire.HostCallError.failure(message: "The staged file is too large.")
        guard size <= maximumBytes else { throw tooLarge }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else { throw tooLarge }
        return data
    }
}
