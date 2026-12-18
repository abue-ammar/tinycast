import Foundation
import OSLog

enum LegacyExtensionFiles {
    private static let logger = Logger(subsystem: "com.tinycast", category: "ExtensionCleanup")

    static func remove(in support: URL, caches: URL, temporary: URL) {
        if type(of: support) == .typeDirectory {
            for name in [
                "extension-data", "extension-support", "extension-commands.json", "extension-versions.json"
            ] {
                removeItem(support.appending(path: name))
            }
            removeInstalls(in: support.appending(path: "extensions"))
        }
        if type(of: caches) == .typeDirectory {
            let assets = caches.appending(path: "CloudSync")
            for file in contents(of: assets) where LegacyExtensionSync.isRecord(file.lastPathComponent) {
                removeItem(file)
            }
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
                if isInstall(child) {
                    removeItem(child)
                } else {
                    removeIfEmpty(child)
                }
            }
        }
        removeIfEmpty(directory)
    }

    private static func isInstall(_ directory: URL) -> Bool {
        let manifest = directory.appending(path: "package.json")
        guard type(of: manifest) == .typeRegular else { return false }
        if let data = try? Data(contentsOf: manifest),
            let package = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return package["commands"] is [Any] && package["name"] is String
        }
        return contents(of: directory).contains { $0.pathExtension == "js" }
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

    private static func removeItem(_ url: URL) {
        do {
            try FileManager.default.removeItem(atPath: url.path)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            logger.error("Cannot remove legacy extension files: \(error.localizedDescription)")
        }
    }
}
