import Foundation

/// The question a build without the old extension runtime asks before its cleanup deletes anything.
struct LegacyExtensionChoice: Sendable {
    private static let removalConfirmedKey = "legacyExtensionRemovalConfirmed"
    /// Native extensions are due by then, so the kept release resumes update checks.
    static let updateChecksResume = DateComponents(
        calendar: Calendar(identifier: .gregorian), timeZone: .gmt, year: 2027, month: 2, day: 1
    ).date!

    let installs: [LegacyExtensionFiles.Install]
    /// The newest release on this channel that still runs them.
    let release: AvailableRelease
    let diskImage: URL

    init?(defaults: UserDefaults, support: URL, channel: ReleaseChannel) {
        guard !defaults.bool(forKey: Self.removalConfirmedKey),
            let version = Self.lastVersion(on: channel)
        else { return nil }
        let installs = LegacyExtensionFiles.installs(in: support)
        guard !installs.isEmpty else { return nil }
        let tag = "v\(version)"
        let assets = URL(string: "https://github.com/\(ReleaseFeed.repository)/releases/download/\(tag)")!
        let archive = "Tinycast-\(version).zip"
        self.installs = installs
        release = AvailableRelease(
            version: version, tag: tag, assetURL: assets.appending(path: archive), assetSize: 0,
            signatureURL: assets.appending(path: "\(archive).sig"), publishedAt: nil)
        diskImage = assets.appending(path: "Tinycast-\(version).dmg")
    }

    /// Persisted, so a cleanup that retries at a later launch never asks again.
    static func confirmRemoval(in defaults: UserDefaults) {
        defaults.set(true, forKey: removalConfirmedKey)
    }

    private static func lastVersion(on channel: ReleaseChannel) -> AppVersion? {
        switch channel {
        case .stable: AppVersion("0.22.0")
        case .beta: AppVersion("0.22.0-beta.157")
        case .development: nil
        }
    }
}
