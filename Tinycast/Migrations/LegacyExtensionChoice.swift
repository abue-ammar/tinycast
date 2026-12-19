import Foundation

/// The question a build without the old extension runtime asks before its cleanup deletes anything.
struct LegacyExtensionChoice: Sendable {
    enum Removal: Int, Sendable {
        case local = 1, localAndICloud
    }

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
        guard Self.confirmedRemoval(in: defaults) == nil,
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

    static func confirmedRemoval(in defaults: UserDefaults) -> Removal? {
        Removal(rawValue: defaults.integer(forKey: removalConfirmedKey))
    }

    /// Enabling sync later must never widen the choice shown in the dialog.
    static func confirmRemoval(in defaults: UserDefaults, includingICloud: Bool) {
        let removal: Removal = includingICloud ? .localAndICloud : .local
        defaults.set(removal.rawValue, forKey: removalConfirmedKey)
    }

    private static func lastVersion(on channel: ReleaseChannel) -> AppVersion? {
        switch channel {
        case .stable: AppVersion("0.22.0")
        case .beta: AppVersion("0.22.0-beta.157")
        case .development: nil
        }
    }
}
