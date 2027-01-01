import CoreGraphics
import Foundation
import os

extension ExtensionIndex {
    func revokes(_ bundle: ExtensionBundle) -> Bool {
        bundle.origin == .store && isRevoked(bundle.id, version: bundle.manifest.version)
    }
}

/// One packed `<id>.tcext`: where it lives, what its manifest says and where it came from.
struct ExtensionBundle: Sendable, Equatable {
    enum Origin: Sendable {
        case store
        #if DEBUG
            /// Packed on this Mac and run without the Store or the signature check.
            case developer
        #endif
    }

    let url: URL
    /// Where its folder lists it, which for a developer bundle can be a link to `url`.
    let location: URL
    let manifest: ExtensionManifest
    let origin: Origin
    /// Retire cached menu artwork when a developer repacks the bundle.
    let iconStamp: Int
    var iconAssets: [String: Data] = [:]

    var id: String { manifest.id }
    var executableURL: URL { url.appending(path: "Contents/MacOS/\(id)", directoryHint: .notDirectory) }
    var dataFolder: URL {
        AppPaths.applicationSupport().appending(path: "ExtensionData/\(id)", directoryHint: .isDirectory)
    }
    /// Where a tree's image paths start.
    var assetsURL: URL { url.appending(path: "Contents/Resources/assets", directoryHint: .isDirectory) }

    static var storeFolder: URL {
        AppPaths.applicationSupport().appending(path: "Extensions", directoryHint: .isDirectory)
    }

    /// Discovery reads manifests and icons without starting an extension process.
    static func available(developerMode: Bool, store: URL = storeFolder) -> [ExtensionBundle] {
        let found = scan(store, origin: .store)
        #if DEBUG
            if developerMode {
                let installed = Set(found.map(\.id))
                return found + scan(developerFolder, origin: .developer).filter { !installed.contains($0.id) }
            }
        #endif
        return found
    }

    #if DEBUG
        /// A symlink to an extension's `.build/<id>.tcext` keeps it current as `tinycast pack` reruns.
        static var developerFolder: URL {
            AppPaths.applicationSupport().appending(path: "DeveloperExtensions", directoryHint: .isDirectory)
        }
    #endif

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    static func load(at location: URL, origin: Origin) throws -> ExtensionBundle {
        let url = location.resolvingSymlinksInPath()
        let manifestURL = url.appending(
            path: "Contents/Resources/extension.json", directoryHint: .notDirectory)
        let manifest = try JSONDecoder().decode(ExtensionManifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.id == url.deletingPathExtension().lastPathComponent, hasReadableNames([manifest.id]),
            manifest.icon.isValid,
            manifest.commands.allSatisfy({ $0.icon?.isValid != false }), hasReadableCommands(manifest)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return ExtensionBundle(
            url: url, location: location, manifest: manifest, origin: origin,
            iconStamp: iconStamp(at: manifestURL),
            iconAssets: iconAssets(in: url, manifest: manifest))
    }

    @concurrent func isCurrent() async -> Bool {
        (try? Self.load(at: location, origin: origin)) == self
            && FileManager.default.isExecutableFile(atPath: executableURL.path)
    }

    private static func iconAssets(in bundle: URL, manifest: ExtensionManifest) -> [String: Data] {
        let resources = bundle.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        let icons = [manifest.icon] + manifest.commands.compactMap(\.icon)
        let paths: Set<String> = Set(icons.compactMap { $0.svg })
        var assets: [String: Data] = [:]
        for path in paths {
            guard let data = readSVG(path, in: resources)?.data else {
                logger.error("Unavailable extension glyph at \(path, privacy: .public)")
                continue
            }
            assets[path] = data
        }
        return assets
    }

    private static func readSVG(_ path: String, in directory: URL) -> (data: Data, mask: CGImage)? {
        guard !Task.isCancelled,
            let data = try? ExtensionStagedFile.read(
                path, in: directory, maximumBytes: ExtensionManifest.Icon.maximumSVGBytes),
            ExtensionManifest.Icon.svgProblem(in: data) == nil,
            let mask = IconCache.mask(for: data)
        else { return nil }
        return (data, mask)
    }

    @concurrent static func loadSVGMask(_ path: String, in directory: URL) async -> CGImage? {
        readSVG(path, in: directory)?.mask
    }

    private static func iconStamp(at url: URL) -> Int {
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return modified.map { Int($0.timeIntervalSince1970 * 1000) } ?? 0
    }

    private static func hasReadableCommands(_ manifest: ExtensionManifest) -> Bool {
        hasReadableNames(manifest.preferences.map(\.name)) && hasReadableNames(manifest.commands.map(\.name))
            && manifest.commands.allSatisfy { command in
                let arguments = command.arguments ?? []
                if let widget = command.widget {
                    guard command.mode == .view, command.interval == nil,
                        widget.interval.seconds >= ExtensionManifest.Interval.minimum.seconds,
                        command.missingArgument(in: [:]) == nil
                    else { return false }
                }
                return arguments.count <= ExtensionManifest.Command.maximumArguments
                    && hasReadableNames(arguments.map(\.name))
                    && hasReadableNames((command.preferences ?? []).map(\.name))
            }
    }

    private static func hasReadableNames(_ names: [String]) -> Bool {
        Set(names).count == names.count
            && names.allSatisfy { $0.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil }
    }

    /// Every bundle in `folder` that reads, by id; one that doesn't is logged and left out.
    static func scan(_ folder: URL, origin: Origin) -> [ExtensionBundle] {
        if origin == .store, !isDirectory(folder) { return [] }
        let urls =
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "tcext" }.compactMap { url in
            if origin == .store, !isDirectory(url) { return nil }
            do {
                // FileManager may list the same Store directory under /var or /private/var.
                let location = origin == .store ? url.resolvingSymlinksInPath() : url
                return try load(at: location, origin: origin)
            } catch {
                logger.error("Skipped \(url.lastPathComponent, privacy: .public): \(error, privacy: .public)")
                return nil
            }
        }
        .sorted { $0.id < $1.id }
    }

    static func isDirectory(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}
