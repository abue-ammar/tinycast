import Foundation

/// A directory of the test's own, under `temporaryDirectory` unless a path must test another parent.
final class ScratchDirectory: Sendable {
    let url: URL

    init(_ label: String = "scratch", in parent: URL = FileManager.default.temporaryDirectory) throws {
        url = parent.appending(path: "tinycast-\(label)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

func directoryChanges(at directory: URL) throws -> AsyncStream<Void> {
    let descriptor = open(directory.path, O_EVTONLY)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let (events, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: descriptor, eventMask: .write, queue: .global())
    source.setEventHandler { continuation.yield() }
    source.setCancelHandler { close(descriptor) }
    continuation.onTermination = { _ in source.cancel() }
    source.activate()
    continuation.yield()
    return events
}
