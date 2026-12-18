import Foundation

nonisolated struct ExtensionFileBookmark: Codable, Equatable, Sendable {
    struct Identity: Codable, Equatable, Sendable {
        let volume: String
        let inode: ino_t
        let birthSeconds: Int
        let birthNanoseconds: Int
        let isFolder: Bool

        init(_ url: URL) throws {
            var info = stat()
            guard stat(url.path, &info) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
            let type = info.st_mode & S_IFMT
            guard type == S_IFREG || type == S_IFDIR else {
                throw ExtensionWire.HostCallError.fileUnavailable
            }
            volume =
                (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
                ?? String(info.st_dev)
            inode = info.st_ino
            birthSeconds = info.st_birthtimespec.tv_sec
            birthNanoseconds = info.st_birthtimespec.tv_nsec
            isFolder = type == S_IFDIR
        }

        @concurrent static func read(_ url: URL) async throws -> Self { try Self(url) }
    }

    private let data: Data
    private let identity: Identity

    var isFolder: Bool { identity.isFolder }

    @concurrent static func create(for choice: URL, kind: ExtensionWire.FileKind?) async throws -> Self {
        guard choice.isFileURL else { throw ExtensionWire.HostCallError.fileUnavailable }
        let url = choice.resolvingSymlinksInPath()
        let identity = try Identity(url)
        guard kind.map({ ($0 == .folder) == identity.isFolder }) ?? true else {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        let data = try url.bookmarkData(
            options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return Self(data: data, identity: identity)
    }

    @concurrent func resolve(relativePath: String? = nil) async throws -> URL {
        var stale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                bookmarkDataIsStale: &stale
            ).resolvingSymlinksInPath()
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw ExtensionWire.HostCallError.fileAccessDenied
        } catch {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        guard try Identity(url) == identity else { throw ExtensionWire.HostCallError.fileUnavailable }
        guard let relativePath else { return url }
        guard identity.isFolder,
            relativePath.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
                Self.isFilename(String($0))
            }), !relativePath.isEmpty
        else {
            throw ExtensionWire.HostCallError.failure(message: "Use a path relative to the selected folder.")
        }
        let child = url.appending(path: relativePath).resolvingSymlinksInPath()
        guard child.pathComponents.starts(with: url.pathComponents),
            child.pathComponents.count > url.pathComponents.count
        else { throw ExtensionWire.HostCallError.fileUnavailable }
        _ = try Identity(child)
        return child
    }

    static func isFilename(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.utf8.contains(0)
    }

    static func accessError(_ code: Int32) -> ExtensionWire.HostCallError {
        switch code {
        case EACCES, EPERM: .fileAccessDenied
        case EEXIST: .destinationExists
        case ENOENT, ENOTDIR, ENXIO, ELOOP: .fileUnavailable
        default: .failure(message: "Tinycast couldn't access the file.")
        }
    }
}
