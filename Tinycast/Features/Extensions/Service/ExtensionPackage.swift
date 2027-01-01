import CryptoKit
import Foundation
import os

nonisolated struct ExtensionPackage: Sendable {
    typealias Verify = @Sendable (URL, String) throws -> Void

    private static let stagingPrefix = ".install-"
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    private let directory: URL
    private let bundle: ExtensionBundle
    private let destination: URL
    private let folder: URL
    private let store: FileHandle

    @concurrent static func prepare(
        _ entry: ExtensionIndexFile.Entry, in folder: URL, fetch: ExtensionIndexStore.Fetch,
        verify: Verify, verifying: @MainActor @Sendable () -> Void
    ) async throws -> Self {
        let archive = entry.archive
        let id = entry.id
        guard id.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil,
            entry.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil,
            archive.path == "packages/\(id)/\(entry.version)/\(id).zip",
            (1...32 * 1024 * 1024).contains(archive.size),
            let url = URL(string: "https://extensions.tinycast.dev/" + archive.path)
        else { throw ExtensionInstallation.Failure.invalidPackage }
        try Task.checkCancellation()
        let (data, response) = try await fetch(URLRequest(url: url, timeoutInterval: 60), archive.size)
        try Task.checkCancellation()
        guard response.statusCode == 200, response.url == url else { throw URLError(.badServerResponse) }
        await verifying()
        guard data.count == archive.size,
            SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == archive.sha256
        else { throw ExtensionInstallation.Failure.invalidPackage }

        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw ExtensionInstallation.Failure.storage
        }
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ExtensionInstallation.Failure.storage }
        let store = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let root = folder.resolvingSymlinksInPath()
        let directory = root.appending(path: stagingPrefix + UUID().uuidString, directoryHint: .isDirectory)
        guard mkdirat(descriptor, directory.lastPathComponent, 0o700) == 0 else {
            throw ExtensionInstallation.Failure.storage
        }
        do {
            try ExtensionArchive(data: data).unpack(id: id, into: directory)
            try Task.checkCancellation()
            let location = directory.appending(path: "\(id).tcext", directoryHint: .isDirectory)
            let bundle = try ExtensionBundle.load(at: location, origin: .store)
            let manifest = bundle.manifest
            guard bundle.id == id, manifest.version == entry.version, manifest.api == entry.api,
                manifest.permissions == entry.permissions,
                manifest.automationTargets == entry.automationTargets,
                manifest.commands == entry.commands, files.isExecutableFile(atPath: bundle.executableURL.path)
            else { throw ExtensionInstallation.Failure.invalidPackage }
            let info = try PropertyListDecoder().decode(
                Info.self, from: Data(contentsOf: location.appending(path: "Contents/Info.plist")))
            guard info.CFBundleIdentifier == ExtensionSignatureService.identifierPrefix + id,
                info.CFBundleExecutable == id, info.CFBundleShortVersionString == entry.version
            else { throw ExtensionInstallation.Failure.invalidPackage }
            do {
                try verify(location, id)
            } catch {
                throw ExtensionInstallation.Failure.invalidSignature
            }
            return Self(
                directory: directory, bundle: bundle,
                destination: root.appending(path: location.lastPathComponent, directoryHint: .isDirectory),
                folder: folder, store: store)
        } catch {
            discard(directory)
            if let error = error as? CocoaError,
                [.fileWriteOutOfSpace, .fileWriteVolumeReadOnly, .fileWriteNoPermission].contains(error.code)
            {
                throw ExtensionInstallation.Failure.storage
            }
            throw error
        }
    }

    private struct Info: Decodable {
        let CFBundleIdentifier: String
        let CFBundleExecutable: String
        let CFBundleShortVersionString: String
    }

    @concurrent func checkDestination(replacing previous: ExtensionBundle?) async throws {
        var original = stat()
        var current = stat()
        guard fstat(store.fileDescriptor, &original) == 0, lstat(folder.path, &current) == 0,
            original.st_dev == current.st_dev, original.st_ino == current.st_ino
        else { throw ExtensionInstallation.Failure.changed }
        if let previous {
            guard previous.origin == .store, previous.url == destination,
                ExtensionBundle.isDirectory(destination), await previous.isCurrent()
            else { throw ExtensionInstallation.Failure.changed }
        }
    }

    func commit(replacing: Bool) throws -> ExtensionBundle {
        let flags = (replacing ? RENAME_SWAP : RENAME_EXCL) | RENAME_NOFOLLOW_ANY
        let source = directory.lastPathComponent + "/" + destination.lastPathComponent
        let root = store.fileDescriptor
        guard renameatx_np(root, source, root, destination.lastPathComponent, UInt32(flags)) == 0 else {
            throw ExtensionInstallation.Failure.storage
        }
        return ExtensionBundle(
            url: destination, location: destination,
            manifest: bundle.manifest, origin: .store, iconStamp: bundle.iconStamp,
            iconAssets: bundle.iconAssets)
    }

    @concurrent func discard() async {
        Self.discard(directory)
    }

    // Only Main's first scan runs before any install can start.
    static func discardAbandoned(in folder: URL) {
        guard ExtensionBundle.isDirectory(folder) else { return }
        do {
            for url in try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil)
            {
                guard !Task.isCancelled else { return }
                let name = url.lastPathComponent
                guard name.hasPrefix(stagingPrefix),
                    UUID(uuidString: String(name.dropFirst(stagingPrefix.count))) != nil,
                    ExtensionBundle.isDirectory(url)
                else { continue }
                discard(url)
            }
        } catch {
            logger.error("Could not list staged Store packages.")
        }
    }

    private static func discard(_ directory: URL) {
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            logger.error("Could not remove a staged Store package.")
        }
    }
}
