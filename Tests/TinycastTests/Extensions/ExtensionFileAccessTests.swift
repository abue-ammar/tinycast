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

    @Test func targetedOpenPassesTheExactURLToTheChosenAppAndHidesBeforeCapture() async throws {
        let item = try makeFile("Café work.code-workspace")
        let editor = URL(filePath: "/test/Code.app")
        let browser = URL(filePath: "/test/Other Browser.app")
        let capture = URL(filePath: "/test/CleanShot X.app")
        var opens: [URL] = []
        var applications: [URL] = []
        var events: [String] = []
        let files = ExtensionFileAccess(
            installed: installed, pick: { _, _ in item }, confirmTrash: { _ in false },
            application: {
                [
                    "com.microsoft.VSCode": editor, "com.apple.Safari": browser,
                    "pl.maketheweb.cleanshotx": capture
                ][$0]
            },
            openInApplication: {
                opens.append($0)
                applications.append($1)
                events.append("open")
            })
        _ = try await files.choose(.file, named: "workspace", for: extensionID)
        try await files.open(
            .file(.init(selection: "workspace")), in: "com.microsoft.VSCode", for: extensionID
        ) {}
        let bookmark = try #require(URL(string: "https://example.com/bookmark"))
        try await files.open(.website(bookmark), in: "com.apple.Safari", for: extensionID) {}
        try await files.open(.cleanShot(.captureText), in: "pl.maketheweb.cleanshotx", for: extensionID) {
            events.append("hide")
        }
        #expect(
            opens.map(\.absoluteString) == [
                item.resolvingSymlinksInPath().absoluteString, bookmark.absoluteString,
                "cleanshot://capture-text"
            ])
        #expect(applications == [editor, browser, capture])
        #expect(events == ["open", "open", "hide", "open"])
        await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
            try await files.open(.website(bookmark), in: "test.missing-browser", for: extensionID) {}
        }
        await #expect(throws: ExtensionWire.HostCallError.self) {
            try await files.open(.website(item), in: "com.apple.Safari", for: extensionID) {}
        }
        #expect(opens.count == 3)
    }

    private func makeFile(_ path: String, contents: String = "fixture") throws -> URL {
        let url = scratch.url.appending(path: path, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }
}
