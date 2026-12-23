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

    @Test(arguments: [SyncSourceID.notes, .snippets])
    @MainActor func incomingCaseVariantsKeepBothPayloads(_ kind: SyncSourceID) async throws {
        let scratch = try ScratchDirectory("case-variants")
        let library = FileLibrary(kind, in: scratch.url)
        await library.open()
        defer { library.stop() }
        let volume = try library.directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        try await library.receive(["Case.md": "first", "case.md": "second"])

        #expect(try library.text(of: "Case.md") == "first")
        let deferred = library.syncState.deferredArrivals(of: kind)
        if volume.volumeSupportsCaseSensitiveNames == true {
            #expect(try library.text(of: "case.md") == "second")
            #expect(deferred.isEmpty)
        } else {
            #expect(deferred.count == 1)
            #expect(deferred[kind.recordName(for: "case.md")]?.payload == Data("second".utf8))
        }
    }

    @Test @MainActor func deletingTheLastSyncedNoteCannotTrashAReplacement() async throws {
        let scratch = try ScratchDirectory("replaced-library")
        let library = FileLibrary(.notes, in: scratch.url)
        await library.open()
        defer { library.stop() }
        try await library.receive(["Work.md": "synced"])
        try library.replaceFolder()
        try Data("unrelated".utf8).write(to: library.directory.appending(path: "Work.md"))

        try await library.receive([:], deleting: ["Work.md"])

        #expect(try library.text(of: "Work.md") == "unrelated")
        #expect(await library.source.snapshot() == nil)
        let deferred = library.syncState.state.deferred
        #expect(deferred[SyncSourceID.notes.recordName(for: "Work.md")]?.isDeletion == true)
    }

    @Test(arguments: [true, false])
    @MainActor func aCaseOnlyRenameNeverTrashesTheIncomingNote(_ oldFileExists: Bool) async throws {
        let scratch = try ScratchDirectory("case-rename")
        let library = FileLibrary(.notes, in: scratch.url)
        await library.open()
        defer { library.stop() }
        try await library.receive(["Work.md": "old"])
        if !oldFileExists {
            try FileManager.default.removeItem(at: library.directory.appending(path: "Work.md"))
        }

        try await library.receive(["work.md": "new"], deleting: ["Work.md"])

        let name = SyncSourceID.notes.recordName(for: "work.md")
        if let waiting = library.syncState.deferredArrivals(of: .notes)[name] {
            #expect(waiting.payload == Data("new".utf8))
            try await library.receive(["work.md": "new"])
        }
        #expect(try library.text(of: "work.md") == "new")
        #expect(library.syncState.state.deferred.isEmpty)
    }

    @Test(arguments: [SyncSourceID.notes, .snippets])
    @MainActor func queuedSavesCannotReadFromAReplacementFolder(_ kind: SyncSourceID) async throws {
        let scratch = try ScratchDirectory("queued-save")
        let library = FileLibrary(kind, in: scratch.url)
        await library.open()
        defer { library.stop() }
        let file = library.directory.appending(path: "Work.md")
        try Data("original".utf8).write(to: file)
        let snapshot = try #require(await library.source.snapshot())
        library.syncState.update {
            _ = $0.ledger.record(snapshot, of: kind, now: .distantPast, includes: { _ in true })
        }
        #expect(await library.source.payload(for: "Work.md") == Data("original".utf8))

        try library.replaceFolder()
        try Data("unrelated".utf8).write(to: file)

        #expect(await library.source.payload(for: "Work.md") == nil)
        #expect(library.syncState.state.ledger.pendingChanges[kind.recordName(for: "Work.md")] == .save)
    }

    @Test(arguments: [true, false])
    @MainActor func changingFoldersStopsTheWholeBatch(_ duringSnapshot: Bool) async throws {
        let scratch = try ScratchDirectory("switch-during-merge")
        let library = FileLibrary(.notes, in: scratch.url)
        await library.open()
        defer { library.stop() }
        try await library.receive(["Work.md": "original"])
        try Data("local".utf8).write(to: library.directory.appending(path: "Plan.md"))
        let next = scratch.url.appending(path: "Next", directoryHint: .isDirectory)
        let replacement = NotesRepository(notesDirectory: next)
        let work = try replacement.create(title: "Work", source: "unrelated")
        let moving = RelocatingNotes(library, to: replacement, duringSnapshot: duringSnapshot)

        try await library.receive(["Plan.md": "incoming", "Work.md": "update"], using: moving)

        #expect(library.notes.notesDirectory == next)
        #expect(try replacement.load(work.id) == work)
        #expect(try replacement.list().count == 1)
        #expect(library.syncState.state.deferred.isEmpty)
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

        try library.replaceFolder()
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
        notes = NotesStore(
            repository: NotesRepository(notesDirectory: directory) { url in
                try FileManager.default.moveItem(at: url, to: root.appending(path: "Trash"))
            })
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

    func replaceFolder() throws {
        let moved = directory.deletingLastPathComponent().appending(path: "Away")
        try FileManager.default.moveItem(at: directory, to: moved)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    func receive(
        _ incoming: [String: String], deleting names: [String] = [],
        using override: (any FileSyncSource)? = nil
    ) async throws {
        let session = CloudSyncSession(
            store: syncState, sources: [override ?? source], isEnabled: { _ in true }, onEvent: { _ in })
        let records = try incoming.map { key, text in
            try CloudSyncRecordCodec.record(
                named: source.id.recordName(for: key), systemFields: nil, key: key,
                payload: Data(text.utf8), modifiedAt: .distantPast, assetDirectory: directory)
        }
        await session.receive(records, deletions: names.map(source.id.recordName(for:)))
        syncState.update { $0.ledger.join([source.id == .notes ? .notes : .snippets]) }
    }

    func text(of name: String) throws -> String {
        try String(contentsOf: directory.appending(path: name), encoding: .utf8)
    }
}

@MainActor
private final class RelocatingNotes: FileSyncSource {
    let id = SyncSourceID.notes
    let library: FileLibrary
    let destination: NotesRepository
    let duringSnapshot: Bool
    var directory: URL { library.notes.notesDirectory }
    var syncState: CloudSyncStateStore { library.syncState }

    init(_ library: FileLibrary, to destination: NotesRepository, duringSnapshot: Bool) {
        self.library = library
        self.destination = destination
        self.duringSnapshot = duringSnapshot
    }

    func observe() {}
    func fileData(for key: String) async -> Data? { await library.source.fileData(for: key) }
    func apply(_ changes: SyncChanges) async -> Set<String> { await library.source.apply(changes) }

    func fileVersions() async -> [String: String]? {
        let versions = await library.source.fileVersions()
        if duringSnapshot { await library.notes.relocate(to: destination) }
        return versions
    }

    func preserveLocal(_ key: String) async -> Bool {
        let saved = await library.source.preserveLocal(key)
        await library.notes.relocate(to: destination)
        return saved
    }
}
