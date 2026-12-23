import Foundation
import Testing

@testable import Tinycast

extension CloudSyncTests {
    @Test(
        arguments: [SyncSourceID.notes, .snippets],
        [
            ("Short.md", "Short.md"),
            (String(repeating: "a", count: 245) + ".md", String(repeating: "a", count: 245) + ".md"),
            ("Case.md", "case.md"),
            ("A.md", "B.md")
        ])
    @MainActor func firstSyncKeepsBothFiles(_ kind: SyncSourceID, _ names: (String, String)) async throws {
        let scratch = try ScratchDirectory("merge-files")
        let library = FileLibrary(kind, in: scratch.url)
        await library.open()
        defer { library.stop() }
        let (local, incoming) = names
        try Data("local".utf8).write(to: library.directory.appending(path: local))

        try await library.receive([incoming: "remote"])

        let files = try FileManager.default.contentsOfDirectory(atPath: library.directory.path)
        #expect(files.count == 2)
        #expect(files.contains(incoming))
        #expect(files.allSatisfy(SyncFileName.isValid))
        let saved = try #require(files.first { $0 != incoming })
        #expect(try library.text(of: saved) == "local")
        #expect(try library.text(of: incoming) == "remote")
        #expect(library.syncState.state.deferred.isEmpty)
    }

    @Test @MainActor func failedPreservationDefersOnlyTheConflictingArrival() async throws {
        let scratch = try ScratchDirectory("defer-note")
        let library = FileLibrary(.notes, in: scratch.url)
        await library.open()
        defer { library.stop() }
        let notes = library.notes
        try #require(await notes.create())
        let active = try #require(notes.activeFileURL)
        try FileManager.default.removeItem(at: active)
        try FileManager.default.createDirectory(at: active, withIntermediateDirectories: false)
        notes.updateSource("unsaved")
        try #require(await !notes.flush())
        try Data("local".utf8).write(to: library.directory.appending(path: "Plan.md"))

        try await library.receive(["Plan.md": "remote", "Other.md": "new"])

        #expect(try library.text(of: "Plan.md") == "local")
        #expect(try library.text(of: "Other.md") == "new")
        let deferred = library.syncState.deferredArrivals(of: .notes)
        #expect(deferred.count == 1)
        #expect(deferred[SyncSourceID.notes.recordName(for: "Plan.md")]?.payload == Data("remote".utf8))
    }

    @Test @MainActor func oneArrivalCannotOverwriteTheCopySavedForAnother() async throws {
        let scratch = try ScratchDirectory("conflicting-arrivals")
        let library = FileLibrary(.notes, in: scratch.url)
        await library.open()
        defer { library.stop() }
        try Data("local".utf8).write(to: library.directory.appending(path: "Plan.md"))
        let copy = "Plan (This Mac).md"

        try await library.receive(["Plan.md": "remote", copy: "other"])

        #expect(try library.text(of: "Plan.md") == "remote")
        #expect(try library.text(of: copy) == "local")
        let deferred = library.syncState.deferredArrivals(of: .notes)
        #expect(deferred[SyncSourceID.notes.recordName(for: copy)]?.payload == Data("other".utf8))
    }

    @Test(arguments: [SyncSourceID.notes, .snippets], [false, true])
    @MainActor func reopeningAMovedLibraryPausesUntilRecovery(_ kind: SyncSourceID, legacy: Bool) async throws
    {
        let scratch = try ScratchDirectory("moved-library")
        let first = FileLibrary(kind, in: scratch.url)
        await first.open()
        try await first.receive(["First.md": "one", "Second.md": "two"])
        first.stop()
        if legacy { first.syncState.update { $0.ledger.folderIDs = [:] } }
        first.syncState.flush()
        let moved = scratch.url.appending(path: "Away")
        try FileManager.default.moveItem(at: first.directory, to: moved)

        let reopened = FileLibrary(kind, in: scratch.url)
        await reopened.open()
        defer { reopened.stop() }
        let source = reopened.source
        #expect(FileManager.default.fileExists(atPath: reopened.directory.path))
        #expect(await source.snapshot() == nil)
        try Data("other".utf8).write(to: reopened.directory.appending(path: "New.md"))
        #expect(await source.snapshot() == nil)
        try FileManager.default.moveItem(at: reopened.directory, to: scratch.url.appending(path: "New"))
        try FileManager.default.moveItem(at: moved, to: reopened.directory)
        let recovered = try #require(await source.snapshot())
        #expect(Set(recovered.keys) == ["First.md", "Second.md"])
        var ledger = reopened.syncState.state.ledger
        #expect(ledger.record(recovered, of: kind, now: .distantPast, includes: { _ in true }).isEmpty)
    }

    @Test(arguments: [SyncSourceID.notes, .snippets])
    @MainActor func freshLibraryAllowsDeletingItsLastFileAndRejoiningAfterReplacement(
        _ kind: SyncSourceID
    ) async throws {
        let scratch = try ScratchDirectory("fresh-library")
        let library = FileLibrary(kind, in: scratch.url)
        await library.open()
        defer { library.stop() }
        #expect(await library.source.snapshot() == [:])
        try await library.receive(["Last.md": "last"])
        try FileManager.default.removeItem(at: library.directory.appending(path: "Last.md"))
        let empty = try #require(await library.source.snapshot())
        var ledger = library.syncState.state.ledger
        let changes = ledger.record(empty, of: kind, now: .distantPast, includes: { _ in true })
        #expect(changes == [kind.recordName(for: "Last.md"): .delete])

        try FileManager.default.moveItem(at: library.directory, to: scratch.url.appending(path: "Away"))
        try FileManager.default.createDirectory(at: library.directory, withIntermediateDirectories: false)
        #expect(await library.source.snapshot() == nil)
        library.syncState.update { $0.ledger.forget(kind == .notes ? .notes : .snippets) }
        try await library.receive(["Last.md": "restored"])
        #expect(try library.text(of: "Last.md") == "restored")
    }
}

@MainActor
private struct FileLibrary {
    let directory: URL
    let notes: NotesStore
    let snippets: SnippetsStore
    let source: any FileSyncSource
    let syncState: CloudSyncStateStore

    init(_ kind: SyncSourceID, in root: URL) {
        directory = root.appending(path: "Library", directoryHint: .isDirectory)
        syncState = CloudSyncStateStore(directory: root.appending(path: "CloudSync"))
        notes = NotesStore(repository: NotesRepository(notesDirectory: directory))
        snippets = SnippetsStore(
            repository: SnippetRepository(applicationSupportRoot: root, snippetsDirectory: directory))
        if kind == .notes {
            source = NoteSyncSource(store: notes, syncState: syncState)
        } else {
            source = SnippetSyncSource(store: snippets, syncState: syncState)
        }
    }

    func open() async {
        if source.id == .notes { _ = await notes.start() } else { await snippets.start() }
    }

    func stop() {
        notes.stop()
        snippets.stop()
    }

    func receive(_ incoming: [String: String]) async throws {
        let session = CloudSyncSession(
            store: syncState, sources: [source], isEnabled: { _ in true }, onEvent: { _ in })
        let records = try incoming.map { key, text in
            try CloudSyncRecordCodec.record(
                named: source.id.recordName(for: key), systemFields: nil, key: key,
                payload: Data(text.utf8), modifiedAt: .distantPast, assetDirectory: directory)
        }
        await session.receive(records, deletions: [])
        syncState.update { $0.ledger.join([source.id == .notes ? .notes : .snippets]) }
    }

    func text(of name: String) throws -> String {
        try String(contentsOf: directory.appending(path: name), encoding: .utf8)
    }
}
