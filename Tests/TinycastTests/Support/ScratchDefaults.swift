import Foundation
import Testing

/// A preferences domain of the test's own, removed with its plist when the test lets go of it.
final class ScratchDefaults {
    private static let prefix = "tinycast-tests-"
    private static let preferences = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Preferences")
    /// cfprefsd rewrites an emptied domain's plist on its next flush, after `deinit` deleted it.
    private static let earlierRunsSwept: Void = sweepEmptyDomains()

    let defaults: UserDefaults
    let name: String

    init(_ label: String = "defaults") throws {
        _ = Self.earlierRunsSwept
        name = "\(Self.prefix)\(label)-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
        CFPreferencesAppSynchronize(name as CFString)
        try? FileManager.default.removeItem(at: Self.preferences.appending(path: "\(name).plist"))
    }

    private static func sweepEmptyDomains() {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: preferences, includingPropertiesForKeys: nil)) ?? []
        for file in files
        where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == "plist" {
            guard let contents = try? NSDictionary(contentsOf: file, error: ()), contents.count == 0
            else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
