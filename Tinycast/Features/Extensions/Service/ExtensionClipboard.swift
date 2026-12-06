import AppKit

@MainActor
final class ExtensionClipboard {
    private let pasteboard: NSPasteboard
    private let directory: URL
    private var isCopying = false
    private var cleanup: Task<Void, Never>?

    init(pasteboard: NSPasteboard, directory: URL) {
        self.pasteboard = pasteboard
        self.directory = directory
    }

    isolated deinit { cleanup?.cancel() }

    func readText() -> String? {
        pasteboard.string(forType: .string)
    }

    func copyFile(_ name: String, from root: URL) async throws {
        try beginCopy(name)
        defer { isCopying = false }
        let url = try await Self.snapshot(name, from: root, in: directory)
        do {
            try Task.checkCancellation()
            try write(url.dataRepresentation, as: .fileURL)
        } catch {
            await Self.remove([url.deletingLastPathComponent()])
            throw error
        }
        startCleanup()
    }

    func copyPNG(_ name: String, from root: URL) async throws {
        try beginCopy(name)
        defer { isCopying = false }
        let data = try await ExtensionDataImage.png(name, in: root)
        try Task.checkCancellation()
        try write(data, as: .png)
    }

    func recognizeImage() async throws -> String? {
        guard let type = pasteboard.availableType(from: [.png, .tiff]),
            let data = pasteboard.data(forType: type)
        else { return nil }
        return try await ExtensionImageOperations.recognize(data)
    }

    private func beginCopy(_ name: String) throws {
        try Task.checkCancellation()
        guard ExtensionFileBookmark.isFilename(name), name.utf8.count <= 255 else {
            throw ExtensionWire.HostCallError.failure(message: "Use a single filename without a folder path.")
        }
        guard !isCopying else {
            throw ExtensionWire.HostCallError.failure(message: "Another extension copy is still in progress.")
        }
        isCopying = true
    }

    private func write(_ data: Data, as type: NSPasteboard.PasteboardType) throws {
        let error = ExtensionWire.HostCallError.failure(message: "The clipboard refused the copy.")
        let item = NSPasteboardItem()
        guard item.setData(data, forType: type),
            item.setData(Data(), forType: ClipboardManager.internalType)
        else { throw error }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { throw error }
    }

    func startCleanup() {
        guard cleanup == nil else { return }
        cleanup = Task { [weak self] in
            var lastSeenChange: Int?
            var lastSweep: Int?
            while !Task.isCancelled {
                guard let change = self?.pasteboard.changeCount else { return }
                if change == lastSeenChange, change != lastSweep,
                    let hasSnapshots = await self?.removeRetiredSnapshots()
                {
                    guard hasSnapshots else { break }
                    lastSweep = change
                }
                lastSeenChange = change
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
            }
            self?.cleanup = nil
        }
    }

    private func removeRetiredSnapshots() async -> Bool? {
        let folders = await Self.snapshots(in: directory)
        guard !isCopying else { return nil }
        let kept = referencedSnapshot()
        await Self.remove(folders.filter { $0.lastPathComponent != kept })
        return isCopying || referencedSnapshot() != nil
    }

    private func referencedSnapshot() -> String? {
        let root = directory.resolvingSymlinksInPath().path
        return PasteboardFiles.urls(on: pasteboard, limit: 1) { file in
            let folder = file.deletingLastPathComponent()
            return folder.deletingLastPathComponent().resolvingSymlinksInPath().path == root
        }.first?.deletingLastPathComponent().lastPathComponent
    }

    @concurrent private static func snapshot(
        _ name: String, from root: URL, in directory: URL
    ) async throws
        -> URL
    {
        let data = try ExtensionStagedFile.read(name, in: root, maximumBytes: 16 << 20)
        try Task.checkCancellation()
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return url
    }

    @concurrent private static func snapshots(in directory: URL) async -> [URL] {
        let folders = try? FileManager.default.contentsOfDirectory(
            at: directory.resolvingSymlinksInPath(), includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles])
        return (folders ?? []).filter { UUID(uuidString: $0.lastPathComponent) != nil }
    }

    @concurrent private static func remove(_ folders: [URL]) async {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
    }
}
