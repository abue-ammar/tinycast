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
