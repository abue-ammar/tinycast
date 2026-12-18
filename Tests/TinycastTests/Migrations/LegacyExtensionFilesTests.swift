import Foundation
import Testing

@testable import Tinycast

struct LegacyExtensionFilesTests {
    private let scratch: ScratchDirectory
    private let support: URL
    private let caches: URL
    private let temporary: URL
    private let files = FileManager.default

    init() throws {
        let scratch = try ScratchDirectory("extension-files")
        self.scratch = scratch
        support = scratch.url.appending(path: "Support")
        caches = scratch.url.appending(path: "Caches")
        temporary = scratch.url.appending(path: "Temp")
    }

    private func write(_ file: URL) throws {
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: file)
    }

    private func install(at root: URL) throws {
        let file = root.appending(path: "old/package.json")
        try write(file)
        try Data(#"{"name":"old","commands":[{"name":"show"}]}"#.utf8).write(to: file)
    }

    private func clean() {
        LegacyExtensionFiles.remove(in: support, caches: caches, temporary: temporary)
    }

    @Test func cleansOrphansAndBuildWorkspacesAndCanRunAgain() throws {
        let workspace = temporary.appending(path: "tinycast-install-\(UUID().uuidString)")
        let obsolete = [
            support.appending(path: "extensions/@team-weather/package.json"),
            support.appending(path: "extensions/@team-weather/show.js"),
            support.appending(path: "extension-data/team-weather.json"),
            support.appending(path: "extension-data/orphan.json"),
            support.appending(path: "extension-support/orphan/cache/file"),
            support.appending(path: "extension-commands.json"),
            support.appending(path: "extension-versions.json"),
            caches.appending(path: "CloudSync/extensions.1234"),
            workspace.appending(path: "extension.zip")
        ]
        let keep =
            [
                "DeveloperExtensions/hello.tcext/Contents/Info.plist", "ExtensionData/hello/file",
                "extensions.json", "installed-extensions.json", "extension-file-selections.json",
                "extension-power.json", "extension-deadlines.json", "notes/a.md"
            ].map { support.appending(path: $0) } + [
                caches.appending(path: "extension-snapshots.json"),
                caches.appending(path: "CloudSync/installedExtensions.1234"),
                temporary.appending(path: "tinycast-install-important/example")
            ]
        for file in obsolete + keep { try write(file) }
        try files.createDirectory(
            at: support.appending(path: "extensions/interrupted"), withIntermediateDirectories: true)
        clean()
        clean()
        for file in obsolete { #expect(!files.fileExists(atPath: file.path)) }
        for file in keep { #expect(try Data(contentsOf: file) == Data("fixture".utf8)) }
        for name in ["extensions", "extension-data", "extension-support"] {
            #expect(!files.fileExists(atPath: support.appending(path: name).path))
        }
        #expect(!files.fileExists(atPath: workspace.path))
    }

    @Test func preservesNativeBundlesAndUnrelatedFilesInTheSameDirectory() throws {
        let root = support.appending(path: "extensions")
        let keep = [
            root.appending(path: "weather.tcext/Contents/Info.plist"),
            root.appending(path: "weather.tcext/package.json"),
            root.appending(path: "unrelated/readme.txt"), root.appending(path: "keep.txt"),
            support.appending(path: "Extensions/hello.tcext/Contents/MacOS/hello")
        ]
        for file in keep { try write(file) }
        let unrelated = root.appending(path: "unrelated/package.json")
        let data = Data(#"{"name":"project","scripts":{"build":"node build.js"}}"#.utf8)
        try data.write(to: unrelated)
        try write(root.appending(path: "unrelated/build.js"))
        try install(at: root)
        clean()
        clean()
        #expect(!files.fileExists(atPath: root.appending(path: "old").path))
        #expect(try Data(contentsOf: unrelated) == data)
        for file in keep { #expect(try Data(contentsOf: file) == Data("fixture".utf8)) }
    }

    @Test func neverFollowsLinksAtTheRootOrInsideAnInstall() throws {
        let outside = scratch.url.appending(path: "outside")
        let file = outside.appending(path: "old/package.json")
        try write(file)
        let root = support.appending(path: "extensions")
        try install(at: root)
        let links = [
            root.appending(path: "old/assets"), root.appending(path: "linked"),
            support.appending(path: "extension-data"), support.appending(path: "extension-support")
        ]
        for link in links { try files.createSymbolicLink(at: link, withDestinationURL: outside) }
        clean()
        #expect(try Data(contentsOf: file) == Data("fixture".utf8))
        #expect(!files.fileExists(atPath: root.path))
        try files.createSymbolicLink(at: root, withDestinationURL: outside)
        clean()
        #expect(!files.fileExists(atPath: root.path))
        #expect(try Data(contentsOf: file) == Data("fixture".utf8))
    }
}
