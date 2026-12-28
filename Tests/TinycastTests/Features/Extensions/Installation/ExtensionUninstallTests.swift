import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Installation {
    @MainActor
    @Suite("Uninstall")
    struct ExtensionUninstallTests {
        private struct TrashFailure: Error {}

        private final class Trash {
            var urls: [URL] = []
        }

        private let scratch: ScratchDirectory
        private let trash = Trash()

        init() throws {
            scratch = try ScratchDirectory("extension-uninstall")
        }

        private var dataFolder: URL { scratch.url.appending(path: "ExtensionData/weather") }

        private var runner: ExtensionUninstallRunner {
            ExtensionUninstallRunner { [trash] in trash.urls.append($0) }
        }

        /// A packed bundle of `manifest`'s shape under `folder`, with nothing to run.
        private func pack(in folder: String) throws -> URL {
            let bundle = scratch.url.appending(path: "\(folder)/weather.tcext")
            let resources = bundle.appending(path: "Contents/Resources")
            try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
            let manifest = ExtensionManifest(
                id: "weather", name: "Weather", version: "1.0.0", description: "A test extension.",
                author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
                commands: [ExtensionManifest.Command(name: "run", title: "Run", mode: .view)])
            try JSONEncoder().encode(manifest).write(to: resources.appending(path: "extension.json"))
            return bundle
        }

        @Test func aBundleAndItsDataGoToTheTrash() throws {
            let url = try pack(in: "Extensions")
            try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            let bundle = try ExtensionBundle.load(at: url, origin: .store)
            try runner.remove(bundle, dataFolder: dataFolder)
            #expect(trash.urls == [bundle.location, dataFolder])
        }

        @Test func anExtensionThatSavedNothingHasNoDataToTrash() throws {
            let bundle = try ExtensionBundle.load(at: pack(in: "Extensions"), origin: .store)
            try runner.remove(bundle, dataFolder: dataFolder)
            #expect(trash.urls == [bundle.location])
        }

        @Test func aDevelopersLinkGoesAndTheirBuildStays() throws {
            let build = try pack(in: "build")
            let link = scratch.url.appending(path: "weather.tcext")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: build)
            let bundle = try ExtensionBundle.load(at: link, origin: .store)
            try runner.remove(bundle, dataFolder: dataFolder)
            #expect(trash.urls.isEmpty)
            #expect(throws: (any Error).self) {
                try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
            }
            #expect(FileManager.default.fileExists(atPath: build.path))
        }

        @Test func pendingLaunchRequiresTheSameBundleAtItsOriginalLink() async throws {
            let build = try pack(in: "build")
            let link = scratch.url.appending(path: "weather.tcext")
            let files = FileManager.default
            try files.createSymbolicLink(at: link, withDestinationURL: build)
            let bundle = try ExtensionBundle.load(at: link, origin: .store)
            #expect(await bundle.isCurrent() == false)
            try files.createDirectory(
                at: bundle.executableURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try #require(
                files.createFile(
                    atPath: bundle.executableURL.path, contents: Data(),
                    attributes: [.posixPermissions: 0o700]))
            #expect(await bundle.isCurrent())
            try runner.remove(bundle, dataFolder: dataFolder)
            #expect(await bundle.isCurrent() == false)
            let replacement = scratch.url.appending(path: "other/weather.tcext")
            try files.createDirectory(
                at: replacement.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: build, to: replacement)
            try files.createSymbolicLink(at: link, withDestinationURL: replacement)
            #expect(await bundle.isCurrent() == false)
        }

        @Test func bundleRemovalIsReportedEvenWhenTrashingDataFails() throws {
            let bundle = try ExtensionBundle.load(at: pack(in: "Extensions"), origin: .store)
            try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            var bundleRemoved = false
            let failing = ExtensionUninstallRunner {
                if $0 == dataFolder { throw TrashFailure() }
            }
            #expect(throws: TrashFailure.self) {
                try failing.remove(bundle, dataFolder: dataFolder) { bundleRemoved = true }
            }
            #expect(bundleRemoved)
        }

        @Test func aBundleThatCannotBeTrashedKeepsItsData() throws {
            let bundle = try ExtensionBundle.load(at: pack(in: "Extensions"), origin: .store)
            try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            let failing = ExtensionUninstallRunner { _ in throw TrashFailure() }
            var bundleRemoved = false
            #expect(throws: TrashFailure.self) {
                try failing.remove(bundle, dataFolder: dataFolder) { bundleRemoved = true }
            }
            #expect(!bundleRemoved)
            #expect(FileManager.default.fileExists(atPath: dataFolder.path))
        }
    }
}
