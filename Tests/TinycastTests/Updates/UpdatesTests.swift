import CryptoKit
import Foundation
import Security
import Testing

@testable import Tinycast

struct UpdatesTests {
    @Test(arguments: [
        ("0.2.1", "0.2.1", false), ("v0.2.1", "0.2.1", false),
        (" 0.2.1 ", "0.2.1", false), ("0.2.0-beta.42", "0.2.0-beta.42", true),
        ("0.2.0-beta.1", "0.2.0-beta.1", true)
    ])
    func parsesAndNormalizesReleaseAndBetaTags(
        _ text: String, _ description: String, _ prerelease: Bool
    ) throws {
        let version = try #require(AppVersion(text))
        #expect(version.description == description)
        #expect(version.isPrerelease == prerelease)
    }

    @Test func readsTheBetaCounter() throws {
        let version = try #require(AppVersion("0.2.0-beta.42"))
        #expect(version.beta == 42)
    }

    @Test(arguments: [
        "0.2", "0.2.1.3", "0.2.x", "0.2.-1", "0.2.0-alpha.1",
        "0.2.0-beta", "0.2.0-beta.x", "", "nightly"
    ])
    func rejectsInvalidTags(_ tag: String) {
        #expect(AppVersion(tag) == nil)
    }

    @Test(arguments: [
        ("1.10.0", "1.9.0"), ("2.0.0", "1.99.99"), ("0.2.1", "0.2.0"),
        ("1.0.0", "1.0.0-beta.5"), ("0.2.0-beta.10", "0.2.0-beta.9"), ("0.3.0-beta.1", "0.2.9")
    ])
    func ordersVersionsByNumericPrecedence(_ later: String, _ earlier: String) throws {
        let newer = try #require(AppVersion(later))
        let older = try #require(AppVersion(earlier))
        #expect(newer > older)
    }

    @Test(arguments: [("0.2.1", "0.2.1", true), ("0.2.0-beta.1", "0.2.0", false)])
    func equalityIncludesThePrereleaseCounter(_ lhs: String, _ rhs: String, _ equal: Bool) throws {
        let first = try #require(AppVersion(lhs))
        let second = try #require(AppVersion(rhs))
        #expect((first == second) == equal)
    }

    @Test func cachesVersionsAsReadableJSONStrings() throws {
        let version = try #require(AppVersion("0.2.0-beta.7"))
        let data = try JSONEncoder().encode(version)
        #expect(try JSONDecoder().decode(AppVersion.self, from: data) == version)
        let text = try #require(String(bytes: data, encoding: .utf8))
        #expect(text == #""0.2.0-beta.7""#)
    }

    @Test func aCorruptCachedVersionFailsToDecode() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(AppVersion.self, from: Data(#""junk""#.utf8))
        }
    }

    @Test(arguments: [
        (String?.some("com.abueammar.tinycast"), ReleaseChannel.stable, true),
        ("com.abueammar.tinycast.beta", .beta, true),
        ("com.abueammar.tinycast.dev", .development, false),
        (String?.none, .development, false)
    ])
    func bundleIdentitySelectsWhetherAndHowTheAppUpdates(
        _ bundleID: String?, _ expected: ReleaseChannel, _ updates: Bool
    ) {
        let channel = ReleaseChannel(bundleID: bundleID)
        #expect(channel == expected)
        #expect(channel.updatesItself == updates)
    }

    @Test(arguments: [
        (ReleaseChannel.stable, false, true), (.stable, true, false),
        (.beta, true, true), (.beta, false, false),
        (.development, true, false), (.development, false, false)
    ])
    func channelsAcceptOnlyTheirOwnReleases(_ channel: ReleaseChannel, _ prerelease: Bool, _ accepts: Bool) {
        #expect(channel.accepts(prerelease: prerelease) == accepts)
    }

    @Test func theLatestStableReleaseKeepsItsPublishedMetadata() throws {
        let expected = try #require(AppVersion("0.3.0"))
        let release = try #require(
            ReleaseFeed.newest(from: channelFeed, channel: .stable, architecture: .appleSilicon))
        #expect(release.version == expected)
        #expect(release.tag == "v0.3.0")
        #expect(release.assetSize == 1024)
        #expect(release.assetURL.absoluteString.hasSuffix(".zip"))
        #expect(release.publishedAt != nil)
    }

    @Test func betaTakesTheNewestPrerelease() throws {
        let expected = try #require(AppVersion("0.4.0-beta.2"))
        let release = try #require(
            ReleaseFeed.newest(from: channelFeed, channel: .beta, architecture: .appleSilicon))
        #expect(release.version == expected)
    }

    @Test func developmentNeverGetsAnOfferEvenWhenTheFeedHasReleases() throws {
        #expect(
            try ReleaseFeed.newest(from: channelFeed, channel: .development, architecture: .appleSilicon)
                == nil)
    }

    @Test(arguments: [Data(), Data("not json".utf8), Data("[]".utf8)])
    func invalidOrEmptyReleaseFeedsHaveNoOffer(_ body: Data) {
        #expect(ReleaseFeed.newest(from: body, channel: .stable, architecture: .appleSilicon) == nil)
    }

    @Test(arguments: [
        Release(tag: "v0.3.0", draft: true), Release(tag: "v0.3.0", assets: []),
        Release(tag: "v0.3.0", assets: ["Tinycast-x.dmg"]), Release(tag: "nightly"),
        Release(tag: "v0.3.0-beta.1")
    ])
    private func theFeedSkipsUninstallableReleases(_ release: Release) throws {
        let body = try JSONEncoder().encode([release])
        #expect(ReleaseFeed.newest(from: body, channel: .stable, architecture: .appleSilicon) == nil)
    }

    @Test func aBadEntryDoesNotHideAnInstallableRelease() throws {
        let body = try JSONEncoder().encode([Release(tag: "v0.3.0"), Release(tag: "junk")])
        let expected = try #require(AppVersion("0.3.0"))
        let release = try #require(
            ReleaseFeed.newest(from: body, channel: .stable, architecture: .appleSilicon))
        #expect(release.version == expected)
    }

    @Test(arguments: [(ReleaseArchitecture.intel, true), (.appleSilicon, false)])
    func eachArchitecturePrefersItsCompatibleZip(
        _ architecture: ReleaseArchitecture, _ universal: Bool
    ) throws {
        let body = try feedWithAssets(["Tinycast-0.3.0.zip", "Tinycast-Universal-0.3.0.zip"])
        let release = try #require(
            ReleaseFeed.newest(from: body, channel: .stable, architecture: architecture))
        #expect(release.assetURL.absoluteString.contains("-Universal-") == universal)
    }

    @Test func aThinOnlyReleaseCannotBeOfferedToIntel() throws {
        let body = try feedWithAssets(["Tinycast-0.3.0.zip"])
        #expect(ReleaseFeed.newest(from: body, channel: .stable, architecture: .intel) == nil)
    }

    @Test func appleSiliconFallsBackToUniversal() throws {
        let body = try feedWithAssets(["Tinycast-Universal-0.3.0.zip"])
        let expected = try #require(AppVersion("0.3.0"))
        let release = try #require(
            ReleaseFeed.newest(from: body, channel: .stable, architecture: .appleSilicon))
        #expect(release.version == expected)
    }

    @Test(arguments: [
        (String?.some("0.3.0"), "0.2.0", true), ("0.2.0", "0.2.0", false),
        (String?.none, "0.2.0", false), ("0.3.0", "0.4.0", false)
    ])
    func onlyAReleaseNewerThanTheRunningVersionIsOffered(
        _ candidate: String?, _ installed: String, _ offered: Bool
    ) throws {
        let running = try #require(AppVersion(installed))
        let latest = try candidate.map { text in
            let version = try #require(AppVersion(text))
            let url = try #require(URL(string: "https://example.invalid/a.zip"))
            return AvailableRelease(
                version: version, tag: "v\(text)", assetURL: url, assetSize: 1,
                signatureURL: nil, publishedAt: nil)
        }
        let offer = ReleaseFeed.offer(latest, running: running)
        if offered {
            let release = try #require(offer)
            #expect(release.version == latest?.version)
        } else {
            #expect(offer == nil)
        }
    }

    @Test(arguments: [
        (ReleaseArchitecture.appleSilicon, "Tinycast-1.0.0.zip.sig"),
        (.intel, "Tinycast-Universal-1.0.0.zip.sig")
    ])
    func aZipUsesItsOwnSignature(_ architecture: ReleaseArchitecture, _ signatureName: String) throws {
        let body = try feedWithAssets(
            [
                "Tinycast-1.0.0.dmg", "Tinycast-1.0.0.zip", "Tinycast-1.0.0.zip.sig",
                "Tinycast-Universal-1.0.0.zip", "Tinycast-Universal-1.0.0.zip.sig"
            ], tag: "v1.0.0")
        let release = try #require(
            ReleaseFeed.newest(from: body, channel: .stable, architecture: architecture))
        let signature = try #require(release.signatureURL)
        #expect(signature.lastPathComponent == signatureName)
    }

    @Test func anUnsignedZipCanStillBeOfferedForIdentityVerification() throws {
        let body = try feedWithAssets(["Tinycast-1.0.0.zip"], tag: "v1.0.0")
        let release = try #require(
            ReleaseFeed.newest(from: body, channel: .stable, architecture: .appleSilicon))
        #expect(release.signatureURL == nil)
    }

    @Test func theDeveloperIDRequirementCompiles() {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString(BundleSignature.developerID as CFString, [], &requirement)
        #expect(status == errSecSuccess)
        #expect(requirement != nil)
    }

    @Test(arguments: [true, false])
    func neitherTrustPathAcceptsAnAppleSystemApp(_ releaseSigned: Bool) {
        let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        #expect(FileManager.default.fileExists(atPath: calculator.path))
        #expect(BundleSignature.trustedHash(of: calculator, releaseSigned: releaseSigned) == nil)
    }

    @Test func aReleaseSignatureCannotMakeUpForAMissingBundleSeal() {
        let missing = URL(filePath: "/nonexistent.app")
        #expect(BundleSignature.trustedHash(of: missing, releaseSigned: true) == nil)
    }

    private enum SignatureInput: Sendable {
        case matching, trailingNewline, tamperedArchive, differentKey, invalidBase64
    }

    @Test(arguments: [
        (SignatureInput.matching, true), (.trailingNewline, true),
        (.tamperedArchive, false), (.differentKey, false), (.invalidBase64, false)
    ])
    private func anUpdateSignatureMustMatchTheArchiveAndKey(_ input: SignatureInput, _ trusted: Bool) throws {
        let key = Curve25519.Signing.PrivateKey()
        let archive = Data("an update archive".utf8)
        let signature = Data(try key.signature(for: archive).base64EncodedString().utf8)
        let bytes = input == .tamperedArchive ? Data("a tampered archive".utf8) : archive
        let publicKey = input == .differentKey ? Curve25519.Signing.PrivateKey().publicKey : key.publicKey
        let signatureFile =
            switch input {
            case .trailingNewline: signature + Data("\n".utf8)
            case .invalidBase64: Data("not base64".utf8)
            default: signature
            }
        #expect(UpdateSignature.isSigned(bytes, by: signatureFile, key: publicKey) == trusted)
    }

    @Test func anIdleAppCanBeInterrupted() {
        #expect(UpdateReadiness.evaluate(UpdateActivity()) == nil)
    }

    private static let activities:
        [(WritableKeyPath<UpdateActivity, Bool> & Sendable, UpdateReadiness.Blocker)] = [
            (\.isPaletteVisible, .paletteOpen), (\.isShowingDialog, .dialogOpen),
            (\.isRecordingHotKey, .recordingHotKey), (\.isUninstalling, .uninstalling),
            (\.isRunningExtension, .runningExtension), (\.isExpandingSnippet, .expandingSnippet)
        ]

    @Test(arguments: activities)
    func aBusyAppReportsTheActivityBlockingInterruption(
        _ flag: WritableKeyPath<UpdateActivity, Bool> & Sendable, _ blocker: UpdateReadiness.Blocker
    ) {
        var activity = UpdateActivity()
        activity[keyPath: flag] = true
        #expect(UpdateReadiness.evaluate(activity) == blocker)
    }

    @Test func theMostCostlyInterruptionWinsWhenSeveralAreActive() {
        var activity = UpdateActivity()
        activity.isPaletteVisible = true
        activity.isShowingDialog = true
        activity.isExpandingSnippet = true
        #expect(UpdateReadiness.evaluate(activity) == .expandingSnippet)
    }

    private struct Release: Encodable, Sendable {
        struct Asset: Encodable, Sendable {
            let name: String
            let size = 1024
            let downloadURL: String

            init(name: String) {
                self.name = name
                downloadURL = "https://example.invalid/\(name)"
            }

            private enum CodingKeys: String, CodingKey {
                case name, size
                case downloadURL = "browser_download_url"
            }
        }

        let tag: String
        var prerelease = false
        var draft = false
        var assets: [Asset]
        let publishedAt = "2026-01-05T12:00:00Z"

        init(
            tag: String, prerelease: Bool = false, draft: Bool = false, assets: [String] = ["Tinycast-x.zip"]
        ) {
            self.tag = tag
            self.prerelease = prerelease
            self.draft = draft
            self.assets = assets.map(Asset.init(name:))
        }

        private enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
            case prerelease, draft, assets
            case publishedAt = "published_at"
        }
    }

    private var channelFeed: Data {
        get throws {
            try JSONEncoder().encode([
                Release(tag: "v0.2.0"), Release(tag: "v0.3.0"),
                Release(tag: "v0.4.0-beta.1", prerelease: true),
                Release(tag: "v0.4.0-beta.2", prerelease: true)
            ])
        }
    }

    private func feedWithAssets(_ assets: [String], tag: String = "v0.3.0") throws -> Data {
        try JSONEncoder().encode([Release(tag: tag, assets: assets)])
    }
}
