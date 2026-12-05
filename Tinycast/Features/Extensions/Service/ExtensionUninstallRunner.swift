import Foundation

/// Takes an extension's files away: its bundle and its data folder go to the Trash.
struct ExtensionUninstallRunner {
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func remove(_ bundle: ExtensionBundle, dataFolder: URL, onBundleRemoved: () -> Void = {}) throws {
        // A developer's link goes alone; the bundle it names is their build.
        if try bundle.location.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            try FileManager.default.removeItem(at: bundle.location)
        } else {
            try trash(bundle.location)
        }
        onBundleRemoved()
        guard FileManager.default.fileExists(atPath: dataFolder.path) else { return }
        try trash(dataFolder)
    }
}
