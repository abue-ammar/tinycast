import Foundation
import Testing

@testable import Tinycast

extension MigrationsSuite {
    @Suite("Legacy Extension Files")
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

        private func write(_ file: URL, _ contents: String = "fixture") throws {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: file)
        }

        private func install(at root: URL) throws {
            try write(
                root.appending(path: "old/package.json"),
                #"{"name":"old","commands":[{"name":"show","title":"Show"}]}"#)
            try write(root.appending(path: "old/show.js"))
        }

        private func clean() {
            LegacyExtensionFiles.remove(in: support, caches: caches, temporary: temporary)
        }

        @Test func cleansOrphansAndBuildWorkspacesAndCanRunAgain() throws {
            let workspace = temporary.appending(path: "tinycast-install-\(UUID().uuidString)")
            let obsolete = [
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
            try write(
                support.appending(path: "extensions/@team-weather/package.json"),
                #"{"name":"@team/weather","commands":[null,{"name":"show","title":"Show"}],"platforms":["macOS"]}"#
            )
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

        @Test(arguments: [
            "{",
            #"{"name":"tools","commands":[]}"#,
            #"{"name":"tools","commands":["lint","test"]}"#,
            #"{"name":"tools","commands":[{"name":"show"}]}"#,
            #"{"name":"tools","commands":[{"title":"Show"}]}"#,
            #"{"name":"other","commands":[{"name":"show","title":"Show"}]}"#,
            #"{"name":"tools","commands":[{"name":"other","title":"Other"}]}"#,
            #"{"name":"tools","commands":[{"name":"show","title":"Show"}],"platforms":["Windows"]}"#
        ])
        func preservesProjectsThatDoNotMatchAnInstall(package: String) throws {
            let folder = support.appending(path: "extensions/tools")
            let manifest = folder.appending(path: "package.json")
            let script = folder.appending(path: "show.js")
            let notes = folder.appending(path: "notes.txt")
            try write(manifest, package)
            try write(script)
            try write(notes)
            clean()
            #expect(try Data(contentsOf: manifest) == Data(package.utf8))
            for file in [script, notes] { #expect(try Data(contentsOf: file) == Data("fixture".utf8)) }
        }

        @Test func retriesAfterAnAssetCannotBeRemoved() throws {
            let root = support.appending(path: "extensions")
            try install(at: root)
            let images = root.appending(path: "old/assets/images")
            let asset = images.appending(path: "icon.png")
            try write(asset)
            try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: images.path)
            defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: images.path) }
            clean()
            #expect(files.fileExists(atPath: asset.path))
            #expect(files.fileExists(atPath: root.appending(path: "old/package.json").path))
            #expect(files.fileExists(atPath: root.appending(path: "old/show.js").path))

            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: images.path)
            clean()
            #expect(!files.fileExists(atPath: root.path))
        }

        @Test func finishesAnInterruptedRemovalWithOnlyTheManifestLeft() throws {
            let root = support.appending(path: "extensions")
            try install(at: root)
            try files.removeItem(at: root.appending(path: "old/show.js"))
            clean()
            #expect(!files.fileExists(atPath: root.path))
        }

        @Test func clearsRetiredDeferredFilesMissingFromTheSyncIndex() throws {
            let directory = support.appending(path: "CloudSync/Deferred")
            let retired = [
                "extensions.0123456789abcdef0123456789abcdef01234567",
                SyncSourceID.settings.recordName(for: "extensions.showInLauncher")
            ]
            let keep = [
                "installedExtensions.1234", SyncSourceID.notes.recordName(for: "project"),
                SyncSourceID.launcherShortcuts.recordName(for: "extension-command:hello/greet"),
                SyncSourceID.settings.recordName(for: "extensions.future")
            ]
            for name in retired + keep { try write(directory.appending(path: name)) }
            let state = support.appending(path: "CloudSync/state.json")
            try write(state)
            clean()
            clean()
            #expect(try files.contentsOfDirectory(atPath: directory.path).sorted() == keep.sorted())
            #expect(try Data(contentsOf: state) == Data("fixture".utf8))
        }

        @Test(arguments: ["CloudSync", "CloudSync/Deferred"])
        func leavesLinkedSyncDirectoriesAlone(path: String) throws {
            let sync = scratch.url.appending(path: "outside/CloudSync")
            let file = sync.appending(path: "Deferred/extensions.0123456789abcdef0123456789abcdef01234567")
            try write(file)
            let link = support.appending(path: path)
            try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.createSymbolicLink(
                at: link, withDestinationURL: scratch.url.appending(path: "outside/" + path))
            clean()
            #expect(try Data(contentsOf: file) == Data("fixture".utf8))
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
}
