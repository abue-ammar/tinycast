import Foundation
import OSLog

enum LegacyExtensionFiles {
    private struct Install {
        let title: String
        let scripts: Set<String>
    }

    private static let logger = Logger(subsystem: "com.tinycast", category: "ExtensionCleanup")

    /// The titles of the installs `remove` would delete, sorted for display.
    static func installedTitles(in support: URL) -> [String] {
        let root = support.appending(path: "extensions")
        guard type(of: root) == .typeDirectory else { return [] }
        return contents(of: root)
            .compactMap { folder in
                guard folder.pathExtension.lowercased() != "tcext", type(of: folder) == .typeDirectory
                else { return nil }
                let manifest = folder.appending(path: "package.json")
                return install(described: manifest, folder: folder.lastPathComponent)?.title
            }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func remove(in support: URL, caches: URL, temporary: URL) {
        if type(of: support) == .typeDirectory {
            for name in [
                "extension-data", "extension-support", "extension-commands.json", "extension-versions.json"
            ] {
                removeItem(support.appending(path: name))
            }
            removeInstalls(in: support.appending(path: "extensions"))
            // A deferred payload reaches disk before its entry in state.json.
            let sync = support.appending(path: "CloudSync")
            if type(of: sync) == .typeDirectory {
                removeSyncFiles(in: sync.appending(path: "Deferred"))
            }
        }
        if type(of: caches) == .typeDirectory {
            removeSyncFiles(in: caches.appending(path: "CloudSync"))
        }
        let prefix = "tinycast-install-"
        for file in contents(of: temporary) {
            let name = file.lastPathComponent
            guard name.hasPrefix(prefix), UUID(uuidString: String(name.dropFirst(prefix.count))) != nil,
                type(of: file) == .typeDirectory
            else { continue }
            removeItem(file)
        }
    }

    private static func removeSyncFiles(in directory: URL) {
        for file in contents(of: directory)
        where LegacyExtensionSync.isRecord(file.lastPathComponent) && type(of: file) == .typeRegular {
            removeItem(file)
        }
    }

    private static func removeInstalls(in directory: URL) {
        if type(of: directory) == .typeSymbolicLink {
            removeItem(directory)
            return
        }
        guard type(of: directory) == .typeDirectory else { return }
        // On a case-insensitive volume this can also be the native Extensions directory.
        for child in contents(of: directory) where child.pathExtension.lowercased() != "tcext" {
            if type(of: child) == .typeSymbolicLink || child.lastPathComponent == ".DS_Store" {
                removeItem(child)
            } else if type(of: child) == .typeDirectory {
                removeInstall(in: child)
                removeIfEmpty(child)
            }
        }
        removeIfEmpty(directory)
    }

    private static func removeInstall(in directory: URL) {
        let files = contents(of: directory)
        guard let manifest = files.first(where: { $0.lastPathComponent == "package.json" }),
            let scripts = install(described: manifest, folder: directory.lastPathComponent)?.scripts
        else { return }

        // A retry needs the manifest and one compiled command until all other files are gone.
        if files.count > 1 {
            guard
                let script = files.first(where: {
                    scripts.contains($0.lastPathComponent) && type(of: $0) == .typeRegular
                })
            else { return }
            for file in files where file != manifest && file != script {
                guard removeItem(file) else { return }
            }
            guard removeItem(script) else { return }
        }
        removeItem(manifest)
    }

    private static func install(described manifest: URL, folder: String) -> Install? {
        guard type(of: manifest) == .typeRegular,
            let data = try? Data(contentsOf: manifest),
            let package = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let name = package["name"] as? String,
            name.replacingOccurrences(of: "/", with: "-") == folder,
            let commands = package["commands"] as? [Any]
        else { return nil }
        if let platforms = package["platforms"] as? [String],
            !platforms.contains(where: { $0.caseInsensitiveCompare("macOS") == .orderedSame })
        {
            return nil
        }
        let scripts = Set(
            commands.compactMap { command -> String? in
                guard let command = command as? [String: Any], command["title"] is String,
                    let name = command["name"] as? String
                else { return nil }
                return name + ".js"
            })
        guard !scripts.isEmpty else { return nil }
        return Install(title: package["title"] as? String ?? name, scripts: scripts)
    }

    private static func removeIfEmpty(_ directory: URL) {
        guard rmdir(directory.path) != 0 else { return }
        let code = errno
        guard code != ENOTEMPTY, code != ENOENT else { return }
        logger.error("Unable to remove the empty legacy extensions directory: \(code)")
    }

    private static func type(of url: URL) -> FileAttributeType? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType
    }

    private static func contents(of directory: URL) -> [URL] {
        guard type(of: directory) == .typeDirectory else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        } catch {
            logger.error("Cannot list legacy extension files: \(error.localizedDescription)")
            return []
        }
    }

    @discardableResult
    private static func removeItem(_ url: URL) -> Bool {
        do {
            try FileManager.default.removeItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return true
        } catch {
            logger.error("Cannot remove legacy extension files: \(error.localizedDescription)")
            return false
        }
    }
}
