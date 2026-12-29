import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Runtime {
    @MainActor
    @Suite("File Access", .timeLimit(.minutes(1)))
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
            var choices = [[second], []]
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in choices.removeFirst() },
                confirmTrash: { _ in false })
            let target = ExtensionWire.FileTarget(selection: "input")
            let chosen = try #require(
                try await files.choose(.file, named: target.selection, for: extensionID))
            #expect(chosen.path == second.resolvingSymlinksInPath().path)
            #expect(chosen.path != first.resolvingSymlinksInPath().path)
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
            record[file: "input"] = .init(
                title: "Shared", bookmark: try await .create(for: shared, kind: .file))
            record[file: "first/input"] = .init(
                title: "First",
                bookmark: try await .create(for: first.deletingLastPathComponent(), kind: .folder)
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
                installed: installed, pick: { _, _, _ in [original] }, confirmTrash: { _ in false })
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
                installed: installed, pick: { _, _, _ in [root] }, confirmTrash: { _ in false })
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

        @Test(arguments: [false, true])
        func anEmptyFinderSelectionAndCancelledPickerLeaveNoGrant(_ multiple: Bool) async throws {
            let file = try makeFile("input.txt")
            let waiting = AsyncStream<CheckedContinuation<[URL], Never>>.makeStream()
            let files = ExtensionFileAccess(
                installed: installed,
                pick: { _, _, _ in await withCheckedContinuation { waiting.continuation.yield($0) } },
                readFinder: { _ in [] }, confirmTrash: { _ in false })
            #expect(try await files.finderSelection(named: "finder", for: extensionID) == nil)
            let choice = Task {
                if multiple {
                    _ = try await files.selectFiles(from: .filePicker, for: extensionID)
                } else {
                    _ = try await files.choose(.file, named: "input", for: extensionID)
                }
            }
            var waits = waiting.stream.makeAsyncIterator()
            let complete = try #require(await waits.next())
            choice.cancel()
            complete.resume(returning: [file])
            await #expect(throws: CancellationError.self) { try await choice.value }
            #expect(try await files.selected(.init(selection: "input"), for: extensionID) == nil)
            let selections = scratch.url.appending(path: "extension-file-selections.json")
            #expect(!FileManager.default.fileExists(atPath: selections.path))
        }

        @Test func finderKeepsOrderAndIndependentTargetsWhenSomeItemsAreUnavailable() async throws {
            let first = try makeFile("Z/Café 海.png")
            let second = try makeFile("A/Café 海.png")
            let denied = try makeFile("private.png")
            let missing = try makeFile("gone.png")
            let link = scratch.url.appending(path: "alias.png")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
            try FileManager.default.removeItem(at: missing)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
            let choices: [URL?] = [first, missing, nil, denied, link]
            let files = ExtensionFileAccess(
                installed: installed, readFinder: { Array(choices.prefix($0)) }, confirmTrash: { _ in false })
            let results = try await files.selectFiles(from: .finder, for: extensionID)
            try #require(results.count == choices.count)
            guard case .selected(let original, let firstTarget) = results[0],
                case .selected(let resolved, let secondTarget) = results[4]
            else { Issue.record("Expected two usable files"); return }
            #expect(original.path == first.resolvingSymlinksInPath().path)
            #expect(resolved.path == second.resolvingSymlinksInPath().path)
            #expect(firstTarget != secondTarget)
            #expect(results[1] == .failed(name: "gone.png", error: .fileUnavailable))
            #expect(results[2] == .failed(name: nil, error: .fileUnavailable))
            #expect(results[3] == .failed(name: "private.png", error: .fileAccessDenied))
            #expect(try await files.selected(secondTarget, for: "another-extension") == nil)
            try FileManager.default.removeItem(at: first)
            await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
                try await files.selected(firstTarget, for: extensionID)
            }
            #expect(try await files.selected(secondTarget, for: extensionID) == resolved)
            #expect(
                !FileManager.default.fileExists(atPath: scratch.url.appending(path: "installed.json").path))
            #expect(
                !FileManager.default.fileExists(
                    atPath: scratch.url.appending(path: "extension-file-selections.json").path))
        }

        @Test func pickingAgainExpiresOnlyThePreviousTemporaryTargets() async throws {
            let file = try makeFile("Folder/file.txt")
            let folder = file.deletingLastPathComponent()
            let files = ExtensionFileAccess(
                installed: installed,
                pick: { kind, _, multiple in
                    #expect(multiple)
                    return [kind == .folder ? folder : file]
                },
                readFinder: { limit in
                    #expect(limit == 1)
                    return [file, folder]
                }, confirmTrash: { _ in false })
            let single = try await files.finderSelection(named: "first", for: extensionID)
            #expect(single?.path == file.resolvingSymlinksInPath().path)
            let first = try await files.selectFiles(from: .filePicker, for: extensionID)
            let next = try await files.selectFiles(from: .folderPicker, for: extensionID)
            guard case .selected(_, let old) = first.first, case .selected(_, let current) = next.first else {
                Issue.record("Expected file and folder targets")
                return
            }
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await files.finderSelection(named: old.selection, for: extensionID)
            }
            #expect(try await files.selected(old, for: extensionID) == nil)
            let child = ExtensionWire.FileTarget(selection: current.selection, relativePath: "file.txt")
            #expect(try await files.selected(child, for: extensionID)?.path == single?.path)
            let escape = ExtensionWire.FileTarget(selection: current.selection, relativePath: "../file.txt")
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await files.selected(escape, for: extensionID)
            }
            #expect(try await files.selected(.init(selection: "first"), for: extensionID) == single)
        }

        @Test(arguments: [ExtensionWire.FileSelectionSource.finder, .filePicker])
        func emptyAndOversizedSelectionsPreserveTheLastAcceptedGroup(
            _ source: ExtensionWire.FileSelectionSource
        ) async throws {
            let file = try makeFile("input")
            let limit = ExtensionWire.maximumSelectedFiles
            let batch = Array(repeating: file, count: limit)
            var choices = [batch, batch + [file], []]
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in choices.removeFirst() },
                readFinder: { limit in Array(choices.removeFirst().prefix(limit)) },
                confirmTrash: { _ in false })
            let accepted = try await files.selectFiles(from: source, for: extensionID)
            try #require(accepted.count == limit)
            guard case .selected(let url, let target) = accepted.last else {
                Issue.record("Expected the final file at the limit")
                return
            }
            await #expect(
                throws: ExtensionWire.HostCallError.failure(
                    message: "Select at most \(limit) items at a time.")
            ) {
                try await files.selectFiles(from: source, for: extensionID)
            }
            #expect(try await files.selectFiles(from: source, for: extensionID).isEmpty)
            #expect(try await files.selected(target, for: extensionID) == url)
        }

        @Test func quickLookUsesOnlyPreviewableFilesInsideTheExtensionsSelection() async throws {
            let report = try makeFile("Reports.txt/Report.txt")
            let folder = report.deletingLastPathComponent()
            let outside = try makeFile("Outside.txt")
            try FileManager.default.createSymbolicLink(
                at: folder.appending(path: "Shortcut.txt"), withDestinationURL: outside)
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in [folder] }, confirmTrash: { _ in false })
            _ = try await files.choose(.folder, named: "reports", for: extensionID)

            let target = ExtensionWire.FileTarget(selection: "reports", relativePath: "Report.txt")
            #expect(
                try await files.previewURL(target, for: extensionID).path
                    == report.resolvingSymlinksInPath().path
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
                installed: installed, pick: { _, _, _ in [output] }, confirmTrash: { _ in false })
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
                installed: installed, pick: { _, _, _ in [file] }, confirmTrash: { _ in false },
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
            let completed = try await files.perform(
                .openWith, on: .init(selection: "input"), for: extensionID)
            #expect(completed == !cancel)
            #expect(opened == (cancel ? [] : [editor]))
        }

        @Test func openWithRejectsFoldersAndMissingHandlersBeforePrompting() async throws {
            let file = try makeFile("Folder/Report.txt")
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in [file.deletingLastPathComponent()] },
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
                installed: installed, pick: { _, _, _ in [file.deletingLastPathComponent()] },
                confirmTrash: { _ in false }, handlers: { _ in ([app], nil) },
                chooseApplication: { _, _, preferred in
                    #expect(preferred == nil)
                    #expect(throws: Never.self) {
                        try Data("replacement".utf8).write(to: file, options: .atomic)
                    }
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
                installed: installed, pick: { _, _, _ in [file] }, confirmTrash: { _ in false },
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
                installed: installed, pick: { _, _, _ in [file] }, confirmTrash: { _ in false },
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
                installed: installed, pick: { _, _, _ in [file] }, confirmTrash: { _ in false },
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
                installed: installed, pick: { _, _, _ in [item] }, confirmTrash: { _ in false },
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
            let identifier = "com.example.host"
            let companion = try makeCompanion(bundleID: identifier)
            let link = try #require(URL(string: "fixture://sample"))
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in [] }, confirmTrash: { _ in false },
                hostBundleID: identifier, application: { _ in companion },
                openInApplication: { _, _ in Issue.record("The deep link should be rejected before opening") }
            )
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

        @Test func editsRejectPathsLinksAndAmbiguousRenames() async throws {
            let source = try makeFile("downloads/source.txt")
            let folder = source.deletingLastPathComponent()
            let alias = folder.appending(component: "link")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
            for names in [[], [""], ["."], [".."], ["./source.txt"], ["link"], ["source.txt", "source.txt"]] {
                await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
                    try await ExtensionFileEdit.prepare(.trash, in: folder, names: names, newName: nil)
                }
            }
            for name in ["", " ", ".", "..", "source.txt", "../moved", "/absolute", "a\0b"] {
                await #expect(throws: ExtensionWire.HostCallError.fileUnavailable) {
                    try await ExtensionFileEdit.prepare(
                        .rename, in: folder, names: ["source.txt"], newName: name)
                }
            }
            #expect(try Data(contentsOf: source) == Data("fixture".utf8))
        }

        @Test func fileEditCancellationAndReplacementLeaveTheNewFileIntact() async throws {
            let source = try makeFile("inbox/report.txt")
            let folder = source.deletingLastPathComponent()
            let target = ExtensionWire.FileTarget(selection: "inbox")
            var confirmations = [false, true]
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in [folder] }, confirmTrash: { _ in false },
                confirmEdit: { edit, _ in
                    #expect(edit.names == ["report.txt"])
                    guard confirmations.removeFirst() else { return false }
                    do {
                        try Data("replacement".utf8).write(to: source, options: .atomic)
                        return true
                    } catch { Issue.record(error); return false }
                })
            _ = try await files.choose(.folder, named: "inbox", for: extensionID)
            let cancelled = try await files.edit(
                .deletePermanently, in: target, names: ["report.txt"], newName: nil, for: extensionID)
            #expect(cancelled == nil)
            #expect(try Data(contentsOf: source) == Data("fixture".utf8))
            let result = try await files.edit(
                .deletePermanently, in: target, names: ["report.txt"], newName: nil, for: extensionID)
            #expect(result == [.fileUnavailable])
            #expect(try Data(contentsOf: source) == Data("replacement".utf8))
        }

        @Test func moveReportsEachCollisionAndNeverOverwrites() async throws {
            let source = try makeFile("inbox/a.txt", contents: "first")
            let other = try makeFile("inbox/b.txt", contents: "second")
            let existing = try makeFile("out/a.txt", contents: "keep")
            let destination = existing.deletingLastPathComponent()
            let target = ExtensionWire.FileTarget(selection: "inbox")
            var choices = [[source.deletingLastPathComponent()], [], [destination]]
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in choices.removeFirst() },
                confirmTrash: { _ in false },
                confirmEdit: { edit, choice in
                    #expect(edit.operation == .move)
                    #expect(edit.names == ["a.txt", "b.txt"])
                    #expect(choice == destination)
                    return true
                })
            _ = try await files.choose(.folder, named: "inbox", for: extensionID)
            let names = ["a.txt", "b.txt"]
            let cancelled = try await files.edit(
                .move, in: target, names: names, newName: nil, for: extensionID)
            #expect(cancelled == nil)
            let result = try await files.edit(.move, in: target, names: names, newName: nil, for: extensionID)
            #expect(result == [.destinationExists, nil])
            #expect(try Data(contentsOf: existing) == Data("keep".utf8))
            #expect(try Data(contentsOf: source) == Data("first".utf8))
            #expect(!FileManager.default.fileExists(atPath: other.path))
            #expect(try Data(contentsOf: destination.appending(component: "b.txt")) == Data("second".utf8))
        }

        @Test func permanentDeletionListsEveryTargetAndWarnsAboutFolderContents() async throws {
            let folder = try makeFile("inbox/a.txt").deletingLastPathComponent()
            _ = try makeFile("inbox/b.txt")
            _ = try makeFile("inbox/c.txt")
            _ = try makeFile("inbox/Projects/work.txt")
            let names = ["a.txt", "b.txt", "c.txt", "Projects"]
            let edit = try await ExtensionFileEdit.prepare(
                .deletePermanently, in: folder, names: names, newName: nil)
            let request = DialogController.fileEditRequest(edit, destination: nil)
            let warning = String(
                localized: "Selected folders and all their contents will be permanently deleted.")
            #expect(request.defaultIndex == request.cancelIndex)
            #expect(request.files.map(\.name) == names)
            #expect(request.files.filter(\.isFolder).map(\.name) == ["Projects"])
            #expect(request.message?.contains(warning) == true)

            let single = try await ExtensionFileEdit.prepare(
                .deletePermanently, in: folder, names: ["a.txt"], newName: nil)
            let singleRequest = DialogController.fileEditRequest(single, destination: nil)
            #expect(singleRequest.files.map(\.name) == ["a.txt"])
            #expect(singleRequest.message?.contains(warning) == false)
        }

        @Test func renameAndRemovalOnlyAffectConfirmedNames() async throws {
            let source = try makeFile("inbox/source.txt")
            let other = try makeFile("inbox/keep.txt", contents: "untouched")
            let folder = source.deletingLastPathComponent()
            let target = ExtensionWire.FileTarget(selection: "inbox")
            let files = ExtensionFileAccess(
                installed: installed, pick: { _, _, _ in [folder] }, confirmTrash: { _ in false },
                confirmEdit: { _, _ in true })
            _ = try await files.choose(.folder, named: "inbox", for: extensionID)
            let conflict = try await files.edit(
                .rename, in: target, names: ["source.txt"], newName: "keep.txt", for: extensionID)
            #expect(conflict == [.destinationExists])
            let result = try await files.edit(
                .rename, in: target, names: ["source.txt"], newName: "Report.txt", for: extensionID)
            #expect(result == [nil])
            let renamed = folder.appending(component: "Report.txt")
            #expect(try Data(contentsOf: renamed) == Data("fixture".utf8))
            let removal = try await files.edit(
                .deletePermanently, in: target, names: ["Report.txt"], newName: nil, for: extensionID)
            #expect(removal == [nil])
            #expect(!FileManager.default.fileExists(atPath: renamed.path))
            #expect(try Data(contentsOf: other) == Data("untouched".utf8))
        }

        private func makeFile(_ path: String, contents: String = "fixture") throws -> URL {
            let url = scratch.url.appending(path: path, directoryHint: .notDirectory)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
            return url
        }
    }
}
