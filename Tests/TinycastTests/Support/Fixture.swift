import AppKit
import Testing

enum Fixture {
    // SwiftPM's process looks terminated to NSRunningApplication until AppKit initializes.
    @MainActor static var hostApplication: NSRunningApplication {
        _ = NSApplication.shared
        return .current
    }

    static func url(_ path: String) throws -> URL {
        let root = try #require(#bundle.resourceURL).appending(path: "Fixtures")
        let url = root.appending(path: path)
        try #require(FileManager.default.fileExists(atPath: url.path), "no fixture at Fixtures/\(path)")
        return url
    }
}
