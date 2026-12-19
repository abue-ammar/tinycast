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

        private func install(_ name: String, title: String? = nil) throws {
            let folder = name.replacingOccurrences(of: "/", with: "-")
            let titleField = title.map { #","title":"\#($0)""# } ?? ""
            try write(
                "\(folder)/package.json",
                #"{"name":"\#(name)"\#(titleField),"commands":[{"name":"show","title":"Show"}]}"#)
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

            #expect(try #require(choice(on: .stable)).titles == ["GitHub", "linear", "Spotify Player"])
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
            try write("hello.tcext/Contents/Info.plist")
            #expect(choice(on: .stable) == nil)
            try install("linear")
            #expect(choice(on: .development) == nil)
        }

        @Test func confirmedRemovalNeverAsksAgain() throws {
            try install("linear")
            LegacyExtensionChoice.confirmRemoval(in: preferences.defaults)

            #expect(choice(on: .stable) == nil)
            #expect(choice(on: .beta) == nil)
        }
    }
}
