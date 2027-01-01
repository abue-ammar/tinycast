import Foundation
import Observation
import Testing

@testable import Tinycast

extension SettingsSuite {
    @MainActor
    @Suite("Settings File")
    struct SettingsFileTests {
        @Test(arguments: SettingsFileKey.allCases)
        func eachKeyHasOneSectionAndOneName(_ key: SettingsFileKey) {
            #expect(key.rawValue.split(separator: ".", omittingEmptySubsequences: false).count == 2)
            #expect(!key.section.isEmpty)
            #expect(!key.name.isEmpty)
        }

        @Test func eachSectionOccupiesOneRunOfKeys() {
            var runs: [String] = []
            for key in SettingsFileKey.allCases where runs.last != key.section {
                runs.append(key.section)
            }
            #expect(runs.count == Set(runs).count)
        }

        @Test func sectionsFollowSidebarOrder() {
            #expect(
                SettingsFileKey.sections == [
                    "general", "appearance", "hyperKey", "calculator", "search", "applications",
                    "systemSettings", "systemActions", "commands", "quicklinks", "appleShortcuts", "ai",
                    "quickActions", "dictation", "fileSearch", "notes", "snippets", "navigation",
                    "windowManagement", "clipboard", "emoji", "calendar", "extensions"
                ])
        }

        @Test(arguments: [
            "snippets.enabled", "calendar.enabled", "calendar.autoJoinMeetings",
            "calendar.cameraPreview", "quickActions.enabled", "ai.mcpEnabled", "mcp.enabled",
            "clipboard.textSearchEnabled", "dictation.enabled", "extensions.enabled"
        ])
        func capabilityGrantsHaveNoFileKey(_ path: String) {
            #expect(SettingsFileKey(rawValue: path) == nil)
        }

        @Test func automaticExtensionUpdatesPersistWithoutEnablingExtensions() throws {
            let preferences = try ScratchDefaults("extension-updates")
            let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
            #expect(settings.automaticallyUpdateExtensions)
            settings.automaticallyUpdateExtensions = false
            let reopened = AppSettings(defaults: preferences.defaults, domain: preferences.name)
            #expect(!reopened.automaticallyUpdateExtensions)
            #expect(!reopened.extensionsEnabled)
            #expect(SyncSettingScope.category(of: "extensions.automaticUpdates") == .otherSettings)
        }

        @Test(arguments: [(SettingsFileJSON.bool(false), false), (1, nil), ("true", nil)])
        func booleansRequireAJSONBoolean(_ json: SettingsFileJSON, _ expected: Bool?) {
            #expect(Bool(settingsJSON: json) == expected)
        }

        @Test(arguments: [(30 as SettingsFileJSON, 30), (.number(1.5), nil), ("30", nil)])
        func integersRequireAWholeJSONNumber(_ json: SettingsFileJSON, _ expected: Int?) {
            #expect(Int(settingsJSON: json) == expected)
        }

        @Test func stringsPreserveUnicodeAndSlashes() {
            #expect(String(settingsJSON: "é/x") == "é/x")
        }

        @Test(arguments: [
            (SettingsFileJSON.array(["a", "b"]), ["a", "b"] as [String]?),
            (.array(["a", 1]), nil)
        ])
        func everyListElementMustDecode(_ json: SettingsFileJSON, _ expected: [String]?) {
            #expect([String](settingsJSON: json) == expected)
        }

        @Test(arguments: [(SettingsFileJSON.null, String??.some(nil)), ("x", .some("x")), (1, nil)])
        func optionalValuesDistinguishNullFromAnInvalidType(_ json: SettingsFileJSON, _ expected: String??) {
            #expect(String?(settingsJSON: json) == expected)
        }

        @Test func absentOptionalValuesWriteNull() {
            #expect((nil as String?).settingsJSON == .null)
        }

        @Test(arguments: [("mint" as SettingsFileJSON, Flavor.mint), ("chocolate", nil)])
        private func rawEnumsAcceptOnlyDeclaredValues(_ json: SettingsFileJSON, _ expected: Flavor?) {
            #expect(Flavor(settingsJSON: json) == expected)
        }

        @Test func rawEnumsWriteTheirRawValue() {
            #expect(Flavor.vanilla.settingsJSON == "vanilla")
        }

        @Test(arguments: [(7 as SettingsFileJSON, Retention.week), ("forever", .forever), (-1, nil)])
        private func tokenEnumsAcceptOnlyTheirFileSpelling(_ json: SettingsFileJSON, _ expected: Retention?) {
            #expect(Retention(settingsJSON: json) == expected)
        }

        @Test func tokenEnumsWriteTheirFileSpelling() {
            #expect(Retention.forever.settingsJSON == "forever")
        }

        @Test func rendererOrdersKeysAndUsesTwoSpaceIndents() throws {
            let expected = """
                {
                  "general": {
                    "showInMenuBar": true,
                    "automaticallyCheckForUpdates": false,
                    "popToRootSeconds": 5,
                    "escapeKeyBehavior": "say \\"hi\\"\\\\ / é\\n\\t\\u0001",
                    "autoSwitchInputSource": null
                  },
                  "applications": {
                    "searchScopes": [
                      "/Applications",
                      "~/Applications"
                    ]
                  },
                  "fileSearch": {
                    "ignorePatterns": []
                  },
                  "windowManagement": {
                    "gap": -1.5,
                    "shortcuts": {}
                  }
                }

                """
            let rendered = try #require(
                String(bytes: SettingsFileFormat.render(Self.values), encoding: .utf8))
            #expect(rendered == expected)
        }

        @Test func renderedValuesRoundTripWithoutIssues() throws {
            let parsed = try SettingsFileFormat.parse(SettingsFileFormat.render(Self.values))
            #expect(parsed.values == Self.values)
            #expect(parsed.issues.isEmpty)
        }

        @Test func invalidJSONReportsTheLine() throws {
            let error = #expect(throws: SettingsFileIssue.self) {
                try SettingsFileFormat.parse(Data("{\n  \"general\": x\n}".utf8))
            }
            let issue = try #require(error)
            #expect(issue.invalidJSONDetail?.contains("line 2") == true)
        }

        @Test func aTopLevelArrayIsRejected() {
            #expect(throws: SettingsFileIssue.notAnObject(nil)) {
                try SettingsFileFormat.parse(Data("[1]".utf8))
            }
        }

        @Test func malformedSectionsAndUnknownKeysDoNotDiscardAValidKey() throws {
            let text = #"{"bogus": {}, "general": {"nope": 1, "showInMenuBar": false}, "notes": 3}"#
            let parsed = try SettingsFileFormat.parse(Data(text.utf8))
            #expect(parsed.values[.showInMenuBar] == false)
            #expect(
                parsed.issues == [
                    .unknownSetting("bogus"), .unknownSetting("general.nope"), .notAnObject("notes")
                ])
        }

        @Test(arguments: [
            (
                [SettingsFileIssue.unknownSetting("a.b"), .unwritable],
                "settings.json: unknown setting “a.b” (+1 more)"
            ),
            ([], nil)
        ])
        func summaryShowsTheFirstIssueAndCountsTheRest(_ issues: [SettingsFileIssue], _ expected: String?) {
            #expect(SettingsFileIssue.summary(issues) == expected)
        }

        @Test func importCreatesAMissingFileAndItsParent() throws {
            let mirror = try Mirror()
            mirror.settings.seconds = 15
            mirror.repository.start(importing: true)
            #expect(try mirror.contents.contains(#""popToRootSeconds": 15"#))
        }

        @Test func partialImportPreservesOmittedValuesAndTheOriginalFile() throws {
            let edited = #"{"general": {"showInMenuBar": false, "popToRootSeconds": 30}}"#
            let mirror = try Mirror(text: edited)
            mirror.settings.scopes = ["/Custom"]
            var issues: [[SettingsFileIssue]] = []
            mirror.repository.onIssues = { issues.append($0) }

            mirror.repository.start(importing: true)

            #expect(!mirror.settings.shows)
            #expect(mirror.settings.seconds == 30)
            #expect(mirror.settings.scopes == ["/Custom"])
            #expect(try mirror.contents == edited)
            #expect(issues.isEmpty)
        }

        @Test(.timeLimit(.minutes(1)))
        func monitorRoundTripsExternalEditsAndLocalSaves() async throws {
            var imports = 0
            let mirror = try Mirror(
                text: #"{"general": {"showInMenuBar": false, "popToRootSeconds": 30}}"#,
                commit: {
                    imports += 1
                    return []
                })
            var issues: [[SettingsFileIssue]] = []
            mirror.repository.onIssues = { issues.append($0) }
            mirror.repository.start(importing: true)
            var reloads = mirror.monitorReloads().makeAsyncIterator()

            try mirror.write(#"{"general": {"showInMenuBar": false, "popToRootSeconds": 999}}"#)
            _ = try #require(await reloads.next())

            #expect(mirror.settings.seconds == 30)
            #expect(issues.last == [.invalidValue(.popToRootTimeout)])

            try mirror.write(#"{"general": {"popToRootSeconds": 45}}"#)
            _ = try #require(await reloads.next())

            #expect(mirror.settings.seconds == 45)
            #expect(!mirror.settings.shows)

            let issuesBeforeSaving = issues
            let importsBeforeSaving = imports
            mirror.settings.seconds = 60
            _ = try #require(await reloads.next())

            let contents = try mirror.contents
            #expect(contents.contains(#""popToRootSeconds": 60"#))
            #expect(contents.contains(#""searchScopes""#))
            #expect(imports == importsBeforeSaving)
            #expect(issues == issuesBeforeSaving)
            #expect(mirror.settings.seconds == 60)
            #expect(!mirror.settings.shows)
        }

        @Test(.timeLimit(.minutes(1)))
        func flushWritesWhileTheDebounceIsStillPending() async throws {
            let pending = AsyncStream<Duration>.makeStream()
            let release = AsyncStream<Void>.makeStream()
            let mirror = try Mirror(
                text: #"{"general": {"showInMenuBar": false, "popToRootSeconds": 60}}"#,
                waitBeforeSave: { delay in
                    pending.continuation.yield(delay)
                    var values = release.stream.makeAsyncIterator()
                    _ = await values.next()
                })
            defer { release.continuation.finish() }
            mirror.repository.start(importing: true)
            var delays = pending.stream.makeAsyncIterator()

            mirror.settings.inputSource = "ABC"
            let delay = try #require(await delays.next())
            #expect(delay == .milliseconds(300))
            #expect(try !mirror.contents.contains(#""ABC""#))

            mirror.repository.flush()

            #expect(try mirror.contents.contains(#""ABC""#))
        }

        @Test func importCommitsAfterWritingTheBindingsAndReportsCommitIssues() throws {
            let settings = BoundSettings()
            var showsAtCommit: Bool?
            let issue = SettingsFileIssue.invalidEntry(.showInMenuBar, "moved")
            let mirror = try Mirror(
                text: #"{"general": {"showInMenuBar": false}}"#, settings: settings,
                commit: {
                    showsAtCommit = settings.shows
                    return [issue]
                })
            var issues: [[SettingsFileIssue]] = []
            mirror.repository.onIssues = { issues.append($0) }

            mirror.repository.start(importing: true)

            #expect(showsAtCommit == false)
            #expect(issues == [[issue]])
        }

        @Test func replaceWritesCurrentSettingsWithoutImporting() throws {
            let mirror = try Mirror(text: #"{"general": {"popToRootSeconds": 30}}"#)

            mirror.repository.start(importing: false)

            #expect(mirror.settings.seconds == 0)
            #expect(try mirror.contents.contains(#""popToRootSeconds": 0"#))
        }

        @Test func importReportsAnUnreadableFileAndPreservesIt() throws {
            let mirror = try Mirror(text: "{}")
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: mirror.file.path)
            var issues: [[SettingsFileIssue]] = []
            mirror.repository.onIssues = { issues.append($0) }

            mirror.repository.start(importing: true)

            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: mirror.file.path)
            #expect(issues == [[.unreadable]])
            #expect(try mirror.contents == "{}")
        }

        @Test func replacingThroughASymlinkKeepsTheLinkAndWritesItsTarget() throws {
            let mirror = try Mirror()
            let target = try ScratchDirectory("settings-target")
            let targetFile = target.url.appending(path: "settings.json")
            try Data("{}".utf8).write(to: targetFile)
            try FileManager.default.createDirectory(
                at: mirror.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: mirror.file, withDestinationURL: targetFile)
            mirror.settings.seconds = 15

            mirror.repository.start(importing: false)

            let attributes = try FileManager.default.attributesOfItem(atPath: mirror.file.path)
            #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
            let contents = try String(contentsOf: targetFile, encoding: .utf8)
            #expect(contents.contains(#""popToRootSeconds": 15"#))
        }

        @Test func notesDefaultToApplicationSupport() throws {
            let scratch = try ScratchDirectory()
            let folder = AppPaths.contentFolder(nil, named: "Notes", applicationSupport: scratch.url)
            #expect(folder == scratch.url.appending(path: "Notes", directoryHint: .isDirectory))
        }

        @Test func contentFolderExpandsATilde() throws {
            let scratch = try ScratchDirectory()
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
            let folder = AppPaths.contentFolder(
                "~/Dotfiles/notes", named: "Notes", applicationSupport: scratch.url)
            #expect(folder.path == home + "/Dotfiles/notes")
        }

        @Test(arguments: ["notes", "~notes"])
        func relativeFolderPathsAreRejected(_ path: String) {
            #expect(!AppPaths.isFolderPath(path))
        }

        @Test func contentFolderFollowsASymlink() throws {
            let scratch = try ScratchDirectory()
            let target = scratch.url.appending(path: "dotfiles/snippets")
            let link = scratch.url.appending(path: "Snippets")
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

            let folder = AppPaths.contentFolder(link.path, named: "Snippets", applicationSupport: scratch.url)
            #expect(folder.path == target.resolvingSymlinksInPath().path)
        }

        @Test func choosingTheDefaultFolderClearsTheOverride() throws {
            let scratch = try ScratchDirectory()
            let folder = AppPaths.contentFolder(nil, named: "Snippets", applicationSupport: scratch.url)
            #expect(
                AppPaths.contentFolderSetting(for: folder, named: "Snippets", applicationSupport: scratch.url)
                    == nil)
        }

        @Test func choosingAFolderUnderHomeStoresATildeRelativePath() throws {
            let scratch = try ScratchDirectory()
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
            let folder = URL(filePath: home + "/Dotfiles/snippets")
            #expect(
                AppPaths.contentFolderSetting(for: folder, named: "Snippets", applicationSupport: scratch.url)
                    == "~/Dotfiles/snippets")
        }

        @Test(arguments: [
            ("com.abueammar.tinycast", "tinycast"), ("com.abueammar.tinycast.dev", "tinycast-dev"),
            ("com.abueammar.tinycast.beta", "tinycast-beta"), ("org.example.cast", "org.example.cast")
        ])
        func bundleIDsDetermineTheSettingsPath(_ bundleID: String, _ folder: String) {
            #expect(
                AppPaths.settingsFile(bundleID: bundleID).path.hasSuffix("/.config/\(folder)/settings.json"))
        }

        private static let values: [SettingsFileKey: SettingsFileJSON] = [
            .windowShortcuts: .object([]),
            .autoSwitchInputSource: .null,
            .searchScopes: .array(["/Applications", "~/Applications"]),
            .showInMenuBar: true,
            .automaticallyCheckForUpdates: false,
            .escapeKeyBehavior: "say \"hi\"\\ / é\n\t\u{01}",
            .fileSearchIgnorePatterns: .array([]),
            .popToRootTimeout: 5,
            .windowGap: .number(-1.5)
        ]

        private enum Flavor: String, SettingsFileRawValue {
            case vanilla, mint
        }

        private enum Retention: Int, SettingsFileToken {
            case week = 7
            case forever = -1

            var settingsToken: SettingsFileJSON {
                switch self {
                case .week: 7
                case .forever: "forever"
                }
            }
        }

        @Observable
        fileprivate final class BoundSettings {
            var shows = true
            var seconds = 0
            var inputSource: String?
            var scopes = ["/Applications"]
        }

        @MainActor
        private final class Mirror {
            private let scratch: ScratchDirectory
            let file: URL
            let settings: BoundSettings
            let repository: SettingsFileRepository

            init(
                text: String? = nil, settings: BoundSettings = BoundSettings(),
                waitBeforeSave: (@MainActor (Duration) async throws -> Void)? = nil,
                commit: @escaping () -> [SettingsFileIssue] = { [] }
            ) throws {
                scratch = try ScratchDirectory("settings-file")
                file = scratch.url.appending(path: "config/settings.json")
                self.settings = settings
                let bindings = [
                    SettingsFileBinding(.showInMenuBar, settings, \.shows),
                    SettingsFileBinding(.popToRootTimeout, settings, \.seconds) {
                        (0...90).contains($0) ? $0 : nil
                    },
                    SettingsFileBinding(.autoSwitchInputSource, settings, \.inputSource),
                    SettingsFileBinding(.searchScopes, settings, \.scopes)
                ]
                if let waitBeforeSave {
                    repository = SettingsFileRepository(
                        fileURL: file, bindings: bindings, waitBeforeSave: waitBeforeSave, commit: commit)
                } else {
                    repository = SettingsFileRepository(fileURL: file, bindings: bindings, commit: commit)
                }
                if let text {
                    try FileManager.default.createDirectory(
                        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try write(text)
                }
            }

            func write(_ text: String) throws {
                try Data(text.utf8).write(to: file, options: .atomic)
            }

            var contents: String {
                get throws { try String(contentsOf: file, encoding: .utf8) }
            }

            func monitorReloads() -> AsyncStream<Void> {
                let reloads = AsyncStream<Void>.makeStream()
                repository.onMonitorEventHandled = { reloads.continuation.yield(()) }
                return reloads.stream
            }
        }
    }
}

private extension SettingsFileIssue {
    var invalidJSONDetail: String? {
        guard case .invalidJSON(let detail) = self else { return nil }
        return detail
    }
}
