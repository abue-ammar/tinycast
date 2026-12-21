import Foundation
import os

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
    /// Moves when the icon file does, so a repack or an update retires the cached bitmap.
    let iconStamp: Int
    var commandIcons: [String: EntryIcon] = [:]

    var id: String { manifest.id }
    var executableURL: URL { url.appending(path: "Contents/MacOS/\(id)", directoryHint: .notDirectory) }
    var iconURL: URL { Self.iconURL(of: manifest, in: url) }
    var icon: EntryIcon { .image(path: iconURL.path, stamp: iconStamp) }
    func icon(for command: ExtensionManifest.Command) -> EntryIcon {
        command.icon.flatMap { commandIcons[$0] } ?? icon
    }

    var dataFolder: URL {
        AppPaths.applicationSupport().appending(path: "ExtensionData/\(id)", directoryHint: .isDirectory)
    }
    /// Where a tree's image paths start.
    var assetsURL: URL { url.appending(path: "Contents/Resources/assets", directoryHint: .isDirectory) }

    private static func iconURL(of manifest: ExtensionManifest, in url: URL) -> URL {
        url.appending(path: "Contents/Resources/\(manifest.icon)", directoryHint: .notDirectory)
    }

    /// Discovery reads manifests and icons without starting an extension process.
    static func available(developerMode: Bool) -> [ExtensionBundle] {
        #if DEBUG
            if developerMode { return scan(developerFolder, origin: .developer) }
        #endif
        return []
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
        guard manifest.id == url.deletingPathExtension().lastPathComponent, hasReadableCommands(manifest)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return ExtensionBundle(
            url: url, location: location, manifest: manifest, origin: origin,
            iconStamp: iconStamp(at: iconURL(of: manifest, in: url)),
            commandIcons: commandIcons(in: url, manifest: manifest))
    }

    @concurrent func isCurrent() async -> Bool {
        (try? Self.load(at: location, origin: origin)) == self
            && FileManager.default.isExecutableFile(atPath: executableURL.path)
    }

    private static func commandIcons(in bundle: URL, manifest: ExtensionManifest) -> [String: EntryIcon] {
        let resources = bundle.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        return Set(manifest.commands.compactMap(\.icon)).reduce(into: [:]) { icons, path in
            guard path.wholeMatch(of: /assets\/[A-Za-z0-9._-]+\.png/) != nil else { return }
            let url = resources.appending(path: path, directoryHint: .notDirectory)
            guard url.resolvingSymlinksInPath().path == url.path,
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else { return }
            icons[path] = .image(path: url.path, stamp: iconStamp(at: url))
        }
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
        let urls =
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "tcext" }.compactMap { url in
            do {
                return try load(at: url, origin: origin)
            } catch {
                logger.error("Skipped \(url.lastPathComponent, privacy: .public): \(error, privacy: .public)")
                return nil
            }
        }
        .sorted { $0.id < $1.id }
    }
}
