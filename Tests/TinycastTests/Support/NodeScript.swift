import Foundation
import Testing

@testable import Tinycast

struct NodeScript {
    // The login shell only needs to resolve Node once per test process.
    static let runtime = Task { await ExecutableLocator.locate("node") }

    let executable: URL
    let node: URL

    /// A test host inherits no shell PATH, so a launch that leads with this folder finds `node`.
    init(_ fixture: String, in scratch: ScratchDirectory, named name: String) async throws {
        let bin = scratch.url.appending(path: "bin", directoryHint: .isDirectory)
        executable = bin.appending(path: name)
        node = bin.appending(path: "node")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Fixture.url(fixture), to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let found = try #require(await Self.runtime.value, "the stub needs Node")
        try FileManager.default.createSymbolicLink(at: node, withDestinationURL: found)
    }

    func writeLauncher(to url: URL) throws {
        try Data("#!/bin/sh\nexec '\(node.path)' '\(executable.path)'\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
