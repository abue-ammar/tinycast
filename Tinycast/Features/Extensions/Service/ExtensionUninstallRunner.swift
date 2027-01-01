import Foundation

/// Takes an extension's files away: its bundle and its data folder go to the Trash.
struct ExtensionUninstallRunner {
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    @concurrent static func removeFiles(of bundle: ExtensionBundle) async -> ExtensionCall.Outcome {
        var removed = false
        do {
            if bundle.origin == .store {
                guard ExtensionBundle.isDirectory(bundle.location),
                    try ExtensionBundle.load(at: bundle.location, origin: .store) == bundle
                else { return .failure }
            }
            try Self().remove(bundle, dataFolder: bundle.dataFolder) { removed = true }
            return .success
        } catch {
            return removed ? .cleanupFailed : .failure
        }
    }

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
