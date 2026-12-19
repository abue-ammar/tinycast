import Foundation
import Testing

@testable import Tinycast

extension MigrationsSuite {
    @Suite("Legacy Extension Choice")
    struct LegacyExtensionChoiceTests {
        private let scratch: ScratchDirectory
        private let preferences: ScratchDefaults
        private let support: URL

        init() throws {
            scratch = try ScratchDirectory("extension-choice")
            preferences = try ScratchDefaults("extension-choice")
            support = scratch.url.appending(path: "Support")
        }

        private func write(_ path: String, _ contents: String = "fixture") throws {
            let file = support.appending(path: "extensions/\(path)")
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: file)
        }

        private func install(_ name: String, title: String? = nil, icon: String? = nil) throws {
            let folder = name.replacingOccurrences(of: "/", with: "-")
            let titleField = title.map { #","title":"\#($0)""# } ?? ""
            let iconField = icon.map { #","icon":"\#($0)""# } ?? ""
            try write(
                "\(folder)/package.json",
                #"{"name":"\#(name)"\#(titleField)\#(iconField),"commands":[{"name":"show","title":"Show"}]}"#
            )
            try write("\(folder)/show.js")
        }

        private func choice(on channel: ReleaseChannel) -> LegacyExtensionChoice? {
            LegacyExtensionChoice(defaults: preferences.defaults, support: support, channel: channel)
        }

        @Test func namesEveryRecognizedInstallInDisplayOrder() throws {
            try install("spotify-player", title: "Spotify Player")
            try install("@team/github", title: "GitHub")
            try install("linear")
            try write("hello.tcext/Contents/Info.plist")
            try write("project/package.json", #"{"name":"project","commands":[]}"#)

            let installs = try #require(choice(on: .stable)).installs
            #expect(installs.map(\.title) == ["GitHub", "linear", "Spotify Player"])
        }

        @Test func findsEachIconInAssetsOrTheExtensionFolder() throws {
            try install("github", icon: "logo.png")
            try write("github/assets/logo.png")
            try install("linear", icon: "linear.png")
            try write("linear/linear.png")
            try install("spotify", icon: "missing.png")

            let icons = try #require(choice(on: .stable)).installs.map { $0.icon?.lastPathComponent }
            #expect(icons == ["logo.png", "linear.png", nil])
            let github = try #require(choice(on: .stable)?.installs.first?.icon)
            #expect(github.deletingLastPathComponent().lastPathComponent == "assets")
        }

        @Test func restoresTheLastReleaseOfItsOwnChannel() throws {
            try install("linear")
            let stable = try #require(choice(on: .stable))
            let beta = try #require(choice(on: .beta))
            let downloads = "https://github.com/abue-ammar/tinycast/releases/download"

            #expect(stable.release.version == AppVersion("0.22.0"))
            #expect(stable.release.assetURL.absoluteString == "\(downloads)/v0.22.0/Tinycast-0.22.0.zip")
            #expect(
                stable.release.signatureURL?.absoluteString
                    == "\(downloads)/v0.22.0/Tinycast-0.22.0.zip.sig")
            #expect(stable.diskImage.absoluteString == "\(downloads)/v0.22.0/Tinycast-0.22.0.dmg")
            #expect(beta.release.version == AppVersion("0.22.0-beta.157"))
            #expect(
                beta.release.assetURL.absoluteString
                    == "\(downloads)/v0.22.0-beta.157/Tinycast-0.22.0-beta.157.zip")
        }

        @Test func asksNothingWithoutAnInstallOrARelease() throws {
            #expect(choice(on: .stable) == nil)
            #expect(LegacyExtensionChoice.confirmedRemoval(in: preferences.defaults) == nil)
            try write("hello.tcext/Contents/Info.plist")
            #expect(choice(on: .stable) == nil)
            try install("linear")
            #expect(choice(on: .development) == nil)
        }

        @Test(arguments: [true, false])
        func confirmedRemovalKeepsItsScopeAcrossRelaunch(syncEnabled: Bool) throws {
            try install("linear")
            let defaults = preferences.defaults
            LegacyExtensionChoice.confirmRemoval(in: defaults, includingICloud: syncEnabled)
            defaults.set(!syncEnabled, forKey: "iCloudSyncEnabled")

            let reopened = try #require(UserDefaults(suiteName: preferences.name))
            let expected: LegacyExtensionChoice.Removal = syncEnabled ? .localAndICloud : .local
            #expect(LegacyExtensionChoice.confirmedRemoval(in: reopened) == expected)
            #expect(choice(on: .stable) == nil)
            #expect(choice(on: .beta) == nil)
        }

        @Test func aConfirmationWithoutAScopeOnlyCoversThisMac() {
            preferences.defaults.set(true, forKey: "legacyExtensionRemovalConfirmed")
            #expect(LegacyExtensionChoice.confirmedRemoval(in: preferences.defaults) == .local)
        }
    }
}
