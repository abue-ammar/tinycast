import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExtensionFileAccessTests {
    private let scratch: ScratchDirectory
    private let installed: InstalledExtensionStore
    private let extensionID = "file-probe"

    init() throws {
        scratch = try ScratchDirectory("extension-files")
        installed = InstalledExtensionStore(fileURL: scratch.url.appending(path: "installed.json"))
    }

    @Test func theExactChoiceSurvivesAReopenOutsideOrdinaryPreferences() async throws {
        let name = "Café work.txt"
        let first = try makeFile("first/\(name)", contents: "first")
        let second = try makeFile("second/\(name)", contents: "second")
        var choice: URL? = second
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in choice }, confirmTrash: { _ in false })
        let target = ExtensionWire.FileTarget(selection: "input")
        let chosen = try #require(try await files.choose(.file, named: target.selection, for: extensionID))
        #expect(chosen.path == second.resolvingSymlinksInPath().path)
        #expect(chosen.path != first.resolvingSymlinksInPath().path)
        choice = nil
        #expect(try await files.choose(.file, named: target.selection, for: extensionID) == nil)
        #expect(try await files.selected(target, for: "another-extension") == nil)
        #expect(try await !files.perform(.trash, on: target, for: extensionID))
        #expect(FileManager.default.fileExists(atPath: second.path))

        let records = scratch.url.appending(path: "installed.json")
        let record = ExtensionRecord(preferences: ["show-name": .bool(true)])
        try installed.save(record, for: extensionID)
        let persisted = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: records)) as? NSDictionary)
        let ordinary = try JSONEncoder().encode([extensionID: record])
        let expected = try #require(JSONSerialization.jsonObject(with: ordinary) as? NSDictionary)
        #expect(persisted.isEqual(expected))
        let reopened = ExtensionFileAccess(
            installed: InstalledExtensionStore(fileURL: records), confirmTrash: { _ in false })
        #expect(try await reopened.selected(target, for: extensionID)?.path == chosen.path)
    }

    @Test func filePreferencesUseTheCallingCommandsBookmark() async throws {
        let shared = try makeFile("shared.txt")
        let first = try makeFile("first/details.txt")
        let second = try makeFile("second/details.txt")
        let commandTarget = ExtensionWire.FileTarget(
            selection: "input", relativePath: "details.txt", preferenceScope: .command)
        let sharedTarget = ExtensionWire.FileTarget(selection: "input", preferenceScope: .extensionWide)
        let files = ExtensionFileAccess(installed: installed, confirmTrash: { _ in false })
        var record = ExtensionRecord()
        record[file: "input"] = .init(title: "Shared", bookmark: try await .create(for: shared, kind: .file))
        record[file: "first/input"] = .init(
            title: "First", bookmark: try await .create(for: first.deletingLastPathComponent(), kind: .folder)
        )
        record[file: "second/input"] = .init(
            title: "Second",
            bookmark: try await .create(for: second.deletingLastPathComponent(), kind: .folder))
        try installed.save(record, for: extensionID)

        #expect(
            try await files.selected(sharedTarget, for: extensionID, command: "first")?.path
                == shared.resolvingSymlinksInPath().path)
        #expect(
            try await files.selected(commandTarget, for: extensionID, command: "first")?.path
                == first.resolvingSymlinksInPath().path)
        #expect(
            try await files.selected(commandTarget, for: extensionID, command: "second")?.path
                == second.resolvingSymlinksInPath().path)
        #expect(try await files.selected(commandTarget, for: extensionID, command: "third") == nil)
        #expect(try await files.selected(commandTarget, for: extensionID) == nil)
        let forged = ExtensionWire.FileTarget(selection: "first/input", preferenceScope: .extensionWide)
        #expect(try await files.selected(forged, for: extensionID, command: "second") == nil)
        record[file: "first/input"] = nil
        try installed.save(record, for: extensionID)
        #expect(try await files.selected(commandTarget, for: extensionID, command: "first") == nil)
    }

    @Test func aMovedOrDeletedFileCannotBeSubstitutedByAReplacement() async throws {
        let original = try makeFile("initial.txt")
        let moved = scratch.url.appending(path: "moved.txt")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in original }, confirmTrash: { _ in false })
        let target = ExtensionWire.FileTarget(selection: "input")
        _ = try await files.choose(.file, named: target.selection, for: extensionID)
        try FileManager.default.moveItem(at: original, to: moved)
        _ = try makeFile("initial.txt", contents: "replacement")
        do {
            #expect(
                try await files.selected(target, for: extensionID)?.path
                    == moved.resolvingSymlinksInPath().path)
        } catch ExtensionWire.HostCallError.fileUnavailable {
            #expect(FileManager.default.fileExists(atPath: moved.path))
        }
        try FileManager.default.removeItem(at: moved)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.selected(target, for: extensionID)
        }
    }

    @Test func aSelectedFolderCanOpenItsOwnFilesAndRejectsAnEscape() async throws {
        let child = try makeFile("root/Sources/Café.swift")
        let outside = try makeFile("outside.txt")
        let root = scratch.url.appending(path: "root", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "outside-link"), withDestinationURL: outside)
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in root }, confirmTrash: { _ in false })
        _ = try await files.choose(.folder, named: "workspace", for: extensionID)
        #expect(
            try await files.selected(
                .init(selection: "workspace", relativePath: "Sources/Café.swift"), for: extensionID)?
                .path == child.resolvingSymlinksInPath().path)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.selected(
                .init(selection: "workspace", relativePath: "outside-link"), for: extensionID)
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.selected(
                .init(selection: "workspace", relativePath: "../outside.txt"), for: extensionID)
        }
        try FileManager.default.removeItem(at: root)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.selected(.init(selection: "workspace"), for: extensionID)
        }
    }

    @Test func anEmptyFinderSelectionAndCancelledPickerLeaveNoGrant() async throws {
        let file = try makeFile("input.txt")
        let waiting = AsyncStream<CheckedContinuation<URL?, Never>>.makeStream()
        let files = ExtensionFileAccess(
            installed: installed,
            pick: { _, _ in await withCheckedContinuation { waiting.continuation.yield($0) } },
            readFinder: { nil }, confirmTrash: { _ in false })
        #expect(try await files.finderSelection(named: "finder", for: extensionID) == nil)
        let choice = Task { try await files.choose(.file, named: "input", for: extensionID) }
        var waits = waiting.stream.makeAsyncIterator()
        let complete = try #require(await waits.next())
        choice.cancel()
        complete.resume(returning: file)
        await #expect(throws: CancellationError.self) { try await choice.value }
        #expect(try await files.selected(.init(selection: "input"), for: extensionID) == nil)
    }

    @Test func quickLookUsesOnlyPreviewableFilesInsideTheExtensionsSelection() async throws {
        let report = try makeFile("Reports.txt/Report.txt")
        let folder = report.deletingLastPathComponent()
        let outside = try makeFile("Outside.txt")
        try FileManager.default.createSymbolicLink(
            at: folder.appending(path: "Shortcut.txt"), withDestinationURL: outside)
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in folder }, confirmTrash: { _ in false })
        _ = try await files.choose(.folder, named: "reports", for: extensionID)

        let target = ExtensionWire.FileTarget(selection: "reports", relativePath: "Report.txt")
        #expect(
            try await files.previewURL(target, for: extensionID).path == report.resolvingSymlinksInPath().path
        )
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.previewURL(target, for: "another-extension")
        }
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.previewURL(.init(selection: "reports"), for: extensionID)
        }
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.previewURL(
                .init(selection: "reports", relativePath: "Shortcut.txt"), for: extensionID)
        }
        try FileManager.default.removeItem(at: report)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.previewURL(target, for: extensionID)
        }
    }

    @Test func exportCopiesOnlyAStagedFileAndRefusesAnExistingDestination() async throws {
        let source = try makeFile("staging/staged.txt", contents: "new report")
        let existing = try makeFile("export/Report.txt", contents: "existing report")
        let output = existing.deletingLastPathComponent()
        let staging = source.deletingLastPathComponent()
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in output }, confirmTrash: { _ in false })
        let saved = try #require(try await files.export("staged.txt", as: "Rêport 2.txt", from: staging))
        #expect(try Data(contentsOf: saved) == Data("new report".utf8))
        await #expect(throws: ExtensionWire.HostCallError.destinationExists) {
            try await files.export("staged.txt", as: "Report.txt", from: staging)
        }
        #expect(try Data(contentsOf: existing) == Data("existing report".utf8))
        try FileManager.default.createSymbolicLink(
            at: staging.appending(path: "link.txt"), withDestinationURL: existing)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.export("link.txt", as: "Not copied.txt", from: staging)
        }
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: output.path).sorted() == [
                "Report.txt", "Rêport 2.txt"
            ])
    }

    @Test(arguments: [true, false])
    func openWithMarksTheDefaultAndOnlyOpensTheChosenHandler(_ cancel: Bool) async throws {
        let file = try makeFile("Report.md")
        let editor = try makeCompanion(bundleID: "example.editor", name: "Editor")
        let viewer = try makeCompanion(bundleID: "example.viewer", name: "Viewer")
        var opened: [URL] = []
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file }, confirmTrash: { _ in false },
            handlers: { _ in ([editor, viewer, editor], viewer) },
            chooseApplication: { url, names, preferred in
                #expect(url == file.resolvingSymlinksInPath())
                #expect(names == ["Viewer", "Editor"])
                #expect(preferred == 0)
                return cancel ? nil : 1
            },
            application: { _ in
                Issue.record("A bundle lookup could substitute a different copy"); return nil
            },
            openInApplication: { url, application in
                #expect(url == file.resolvingSymlinksInPath())
                opened.append(application)
            })
        _ = try await files.choose(.file, named: "input", for: extensionID)
        let completed = try await files.perform(.openWith, on: .init(selection: "input"), for: extensionID)
        #expect(completed == !cancel)
        #expect(opened == (cancel ? [] : [editor]))
    }

    @Test func openWithRejectsFoldersAndMissingHandlersBeforePrompting() async throws {
        let file = try makeFile("Folder/Report.txt")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file.deletingLastPathComponent() },
            confirmTrash: { _ in false }, handlers: { _ in ([], nil) },
            chooseApplication: { _, _, _ in
                Issue.record("No valid choices"); return nil
            })
        _ = try await files.choose(.folder, named: "folder", for: extensionID)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.perform(.openWith, on: .init(selection: "folder"), for: extensionID)
        }
        let target = ExtensionWire.FileTarget(selection: "folder", relativePath: "Report.txt")
        await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
            try await files.perform(.openWith, on: target, for: extensionID)
        }
    }

    @Test func openWithRejectsAReplacedChildOfTheSameSelectedFolder() async throws {
        let file = try makeFile("Folder/Report.txt")
        let app = try makeCompanion(bundleID: "example.editor")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file.deletingLastPathComponent() },
            confirmTrash: { _ in false }, handlers: { _ in ([app], nil) },
            chooseApplication: { _, _, preferred in
                #expect(preferred == nil)
                #expect(throws: Never.self) { try Data("replacement".utf8).write(to: file, options: .atomic) }
                return 0
            },
            openInApplication: { _, _ in Issue.record("The file changed during the choice") })
        _ = try await files.choose(.folder, named: "folder", for: extensionID)
        let target = ExtensionWire.FileTarget(selection: "folder", relativePath: "Report.txt")
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.perform(.openWith, on: target, for: extensionID)
        }
    }

    @Test func openWithResolvesTheSelectionAgainEvenIfTheOriginalFileStillExists() async throws {
        let file = try makeFile("Report.md")
        let replacement = try await ExtensionFileBookmark.create(for: makeFile("Other.md"), kind: .file)
        let app = try makeCompanion(bundleID: "example.editor")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file }, confirmTrash: { _ in false },
            handlers: { _ in ([app], app) },
            chooseApplication: { _, _, _ in
                #expect(throws: Never.self) {
                    try installed.saveSelectedFile(replacement, named: "input", for: extensionID)
                }
                return 0
            },
            openInApplication: { _, _ in Issue.record("The selection changed during the choice") })
        _ = try await files.choose(.file, named: "input", for: extensionID)
        await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
            try await files.perform(.openWith, on: .init(selection: "input"), for: extensionID)
        }
    }

    @Test func openWithRejectsAnAppRemovedWhileTheChooserIsOpen() async throws {
        let file = try makeFile("Report.md")
        let app = try makeCompanion(bundleID: "example.editor")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file }, confirmTrash: { _ in false },
            handlers: { _ in ([app], app) },
            chooseApplication: { _, _, _ in
                #expect(throws: Never.self) { try FileManager.default.removeItem(at: app) }
                return 0
            },
            openInApplication: { _, _ in Issue.record("No fallback after the chosen app disappears") })
        _ = try await files.choose(.file, named: "input", for: extensionID)
        await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
            try await files.perform(.openWith, on: .init(selection: "input"), for: extensionID)
        }
    }

    @Test func openWithRechecksAccessAfterTheChoice() async throws {
        let file = try makeFile("Private.txt")
        let app = try makeCompanion(bundleID: "example.editor")
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in file }, confirmTrash: { _ in false },
            handlers: { _ in ([app], app) },
            chooseApplication: { _, _, _ in
                #expect(throws: Never.self) {
                    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
                }
                return 0
            },
            openInApplication: { _, _ in Issue.record("The file is no longer readable") })
        _ = try await files.choose(.file, named: "input", for: extensionID)
        await #expect(throws: ExtensionWire.HostCallError.fileAccessDenied) {
            try await files.perform(.openWith, on: .init(selection: "input"), for: extensionID)
        }
    }

    @Test func targetedOpenPassesTheExactURLToTheChosenAppAndHidesBeforeDeepLink() async throws {
        let item = try makeFile("Café work.code-workspace")
        let editor = URL(filePath: "/test/Editor.app")
        let browser = URL(filePath: "/test/Other Browser.app")
        let companion = try makeCompanion(bundleID: "com.example.companion")
        let link = try #require(URL(string: "fixture://capture-text"))
        var opens: [URL] = []
        var applications: [URL] = []
        var events: [String] = []
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in item }, confirmTrash: { _ in false },
            application: {
                [
                    "com.example.editor": editor, "com.example.browser": browser,
                    "com.example.companion": companion, "com.example.mismatch": companion
                ][$0]
            },
            openInApplication: {
                opens.append($0)
                applications.append($1)
                events.append("open")
            })
        _ = try await files.choose(.file, named: "workspace", for: extensionID)
        try await files.open(
            .file(.init(selection: "workspace")), in: "com.example.editor", for: extensionID
        ) {}
        let bookmark = try #require(URL(string: "https://example.com/bookmark"))
        try await files.open(.website(bookmark), in: "com.example.browser", for: extensionID) {}
        let handoff = Task {
            try await files.open(.deepLink(link), in: "com.example.companion", for: extensionID) {
                events.append("hide")
                // Closing the screen cancels the worker's pending replies.
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        try await handoff.value
        #expect(
            opens.map(\.absoluteString) == [
                item.resolvingSymlinksInPath().absoluteString, bookmark.absoluteString,
                link.absoluteString
            ])
        #expect(applications == [editor, browser, companion])
        #expect(events == ["open", "open", "hide", "open"])
        await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
            try await files.open(.website(bookmark), in: "test.missing-browser", for: extensionID) {}
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.website(item), in: "com.example.browser", for: extensionID) {}
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.deepLink(link), in: "com.example.browser", for: extensionID) {}
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.deepLink(link), in: "com.example.mismatch", for: extensionID) {}
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.deepLink(item), in: "com.example.companion", for: extensionID) {}
        }
        #expect(opens.count == 3)
        #expect(events == ["open", "open", "hide", "open"])
    }

    @Test func targetedDeepLinkRejectsTinycastAsACompanion() async throws {
        let identifier = try #require(Bundle.main.bundleIdentifier)
        let companion = try makeCompanion(bundleID: identifier)
        let link = try #require(URL(string: "fixture://sample"))
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in nil }, confirmTrash: { _ in false },
            application: { _ in companion },
            openInApplication: { _, _ in Issue.record("The deep link should be rejected before opening") })
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.deepLink(link), in: identifier.uppercased(), for: extensionID) {
                Issue.record("The deep link should be rejected before hiding the palette")
            }
        }
    }

    private func makeCompanion(bundleID: String, name: String = "Companion") throws -> URL {
        let companion = scratch.url.appending(path: "\(name).app", directoryHint: .isDirectory)
        let contents = companion.appending(path: "Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundlePackageType": "APPL",
            "CFBundleURLTypes": [["CFBundleURLSchemes": ["fixture"]]]
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        return companion
    }

    private func makeFile(_ path: String, contents: String = "fixture") throws -> URL {
        let url = scratch.url.appending(path: path, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }
}
