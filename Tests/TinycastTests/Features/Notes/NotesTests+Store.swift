import Foundation
import Observation
import Synchronization
import Testing
@testable import Tinycast

extension NotesSuite.NotesTests {
    @Test func firstCreationPersistsSelectionSeparatelyFromTheNote() async throws {
        let session = try NoteSession()
        let store = session.store

        #expect(await store.create())
        #expect(store.activeTitle == "Untitled")
        #expect(store.summaries.count == 1)
        #expect(session.selection == store.activeID)
    }

    @Test(.timeLimit(.minutes(1)))
    func unnamedDraftUpdatesItsTitleAndAutosavesOnlyItsLatestSource() async throws {
        let session = try NoteSession()
        let id = try await session.create()
        let store = session.store
        store.updateSource("# Draft heading\nbody")
        #expect(store.activeTitle == "Draft heading")

        store.updateSource("first")
        store.updateSource("latest searchable body")
        for await dirty in Observations({ store.isDirty }) where !dirty { break }
        try Task.checkCancellation()

        #expect(try session.savedSource(for: id) == "latest searchable body")
    }

    @Test(.timeLimit(.minutes(1)))
    func searchFindsAnotherNoteAndARejectedSelectionCannotChangeTheActiveNote() async throws {
        let session = try NoteSession()
        let store = session.store
        let first = try await session.create(source: "latest searchable body")
        let second = try await session.create()
        #expect(second != first)
        let project = try #require(await store.rename(second, to: "Project"))
        #expect(store.activeID == project)
        #expect(store.activeTitle == "Project")

        store.updateSearchQuery("searchable")
        for await searching in Observations({ store.isSearching }) where !searching { break }
        try Task.checkCancellation()
        #expect(store.searchResults.contains { $0.id == first })
        store.cancelSearch()

        #expect(await !store.select(first, permitsApply: { false }))
        #expect(store.activeID == project)
        #expect(session.selection == project)
        #expect(await store.select(first))
        #expect(store.source == "latest searchable body")
    }

    @Test func switchingNotesFlushesThePreviouslyActiveDraft() async throws {
        let session = try NoteSession()
        let project = try session.repository.create(title: "Project").id
        let first = try await session.create(source: "latest searchable body")
        session.store.updateSource("draft that outlives a switch")

        #expect(await session.store.select(project))

        #expect(try session.savedSource(for: first) == "draft that outlives a switch")
    }

    @Test func creatingANoteSavesAnEditDuringCreation() async throws {
        let session = try NoteSession()
        let first = try await session.create()
        let creation = Task.immediate { await session.store.create(source: "new note") }
        session.store.updateSource("last edit")

        #expect(await creation.value)
        #expect(session.store.source == "new note")
        #expect(try session.savedSource(for: first) == "last edit")
        #expect(try session.repository.list().count == 2)
    }

    @Test func selectingANoteSavesAnEditDuringTheRead() async throws {
        let session = try NoteSession()
        let first = try await session.create()
        let second = try await session.create()
        let selection = Task.immediate { await session.store.select(first) }
        session.store.updateSource("last edit")

        #expect(await selection.value)
        #expect(session.store.activeID == first)
        #expect(try session.savedSource(for: second) == "last edit")
    }

    @Test func retryAfterALateSaveFailureSelectsTheAlreadyCreatedNote() async throws {
        let session = try NoteSession()
        let first = try await session.create()
        let file = session.repository.fileURL(for: first)
        let moved = session.files.root.appending(path: "Away")
        try FileManager.default.moveItem(at: file, to: moved)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let creation = Task.immediate { await session.store.create(source: "new note") }
        session.store.updateSource("last edit")

        #expect(await !creation.value)
        #expect(session.store.activeID == first)
        #expect(session.store.source == "last edit")
        #expect(session.store.isDirty)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: moved, to: file)
        #expect(await session.store.retrySave())
        #expect(await session.store.create(source: "new note"))
        #expect(session.store.source == "new note")
        #expect(try session.savedSource(for: first) == "last edit")
        #expect(try session.repository.list().count == 2)
    }

    @Test func trashingAnotherNoteKeepsTheActiveNote() async throws {
        let session = try NoteSession()
        let project = try session.repository.create(title: "Project").id
        let active = try await session.create()

        #expect(await session.store.trash(project))

        #expect(FileManager.default.fileExists(atPath: session.files.trashed(project).path))
        #expect(session.store.activeID == active)
    }

    @Test func trashingTheLastNoteLeavesAUsableEmptyCollection() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create(source: "draft that outlives a switch")

        try #require(store.source == "draft that outlives a switch")

        #expect(await store.trash(id))
        #expect(store.summaries.isEmpty)
        #expect(store.activeID == nil)
        #expect(store.source.isEmpty)
        #expect(store.isLoaded)

        store.updateSource("ignored with no active note")
        #expect(store.source.isEmpty)
        #expect(await store.create())
        #expect(store.activeID != nil)
    }

    @Test func refreshReloadsExternalEditsEvenWithAnUnchangedModificationDate() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create(source: "- [x] First task\n- [x] Second task\n")
        let file = session.repository.fileURL(for: id)
        let epoch = store.editorEpoch
        let modifiedAt = try #require(
            file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let unchecked = "- [ ] First task\n- [ ] Second task\n"
        try unchecked.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: file.path)

        #expect(await store.start())
        #expect(store.activeID == id)
        #expect(store.source == unchecked)
        #expect(!store.isDirty)
        #expect(store.editorEpoch == epoch + 1)
    }

    @Test func unchangedRefreshPreservesTheEditorAndItsHistory() async throws {
        let session = try NoteSession()
        let store = session.store
        let unchecked = "- [ ] First task\n- [ ] Second task\n"
        _ = try await session.create(source: unchecked)
        let epoch = store.editorEpoch

        #expect(await store.start())
        #expect(store.source == unchecked)
        #expect(store.editorEpoch == epoch)
    }

    @Test func refreshListsExternallyAddedNotesWithoutReplacingTheActiveOne() async throws {
        let session = try NoteSession()
        let id = try await session.create(source: "- [ ] First task\n- [ ] Second task\n")
        let epoch = session.store.editorEpoch
        let other = try session.repository.create(title: "Other", source: "Another note")

        #expect(await session.store.start())
        #expect(session.store.summaries.contains { $0.id == other.id })
        #expect(session.store.activeID == id)
        #expect(session.store.editorEpoch == epoch)
    }

    @Test func refreshUpdatesTheSourceAndDerivedTitle() async throws {
        let session = try NoteSession()
        let id = try await session.create()
        let external = "# Updated elsewhere\n🧑🏽‍💻 Plain text\n"
        try session.files.write(external, id: id, in: session.repository)

        #expect(await session.store.start())
        #expect(session.store.source == external)
        #expect(session.store.activeTitle == "Updated elsewhere")
    }

    @Test func refreshAfterExternalDeletionSelectsTheRemainingNoteThenClearsSelection() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create()
        let other = try session.repository.create(title: "Other", source: "Another note").id
        try FileManager.default.removeItem(at: session.repository.fileURL(for: id))

        #expect(await store.start())
        #expect(store.activeID == other)
        #expect(store.source == "Another note")
        #expect(session.selection == other)

        try FileManager.default.removeItem(at: session.repository.fileURL(for: other))
        #expect(await store.start())
        #expect(store.summaries.isEmpty)
        #expect(store.activeID == nil)
        #expect(store.source.isEmpty)
        #expect(session.selection == nil)

        let epoch = store.editorEpoch
        #expect(await store.start())
        #expect(store.editorEpoch == epoch)
    }

    @Test func refreshingAnUnsavedDraftKeepsItInTheOriginalNote() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create()
        let epoch = store.editorEpoch
        store.updateSource("Unsaved draft")
        store.stop()

        #expect(await store.start())
        #expect(store.source == "Unsaved draft")
        #expect(store.isDirty)
        #expect(store.editorEpoch == epoch)

        #expect(await store.flush())
        #expect(try session.repository.load(id).source == "Unsaved draft")
    }

    @Test(.timeLimit(.minutes(1)))
    func refreshingDuringASaveWaitsAndKeepsEditorHistory() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create()
        let epoch = store.editorEpoch
        let file = session.repository.fileURL(for: id)
        store.updateSource("Draft being saved")

        try await confirmation { writeStarted in
            var refresh: Task<Bool, Never>?
            let presenter = NoteWriteObserver(file: file) {
                writeStarted()
                refresh = Task.immediate { await store.start() }
            }
            NSFileCoordinator.addFilePresenter(presenter)
            defer { NSFileCoordinator.removeFilePresenter(presenter) }

            #expect(await store.flush())
            let reopening = try #require(refresh)
            #expect(await reopening.value)
        }

        #expect(!store.isDirty)
        #expect(store.source == "Draft being saved")
        #expect(store.editorEpoch == epoch)
        #expect(try session.repository.load(id).source == store.source)
    }

    @Test func unreadableExternalEditRetainsThePreviousSourceAndCanBeRetried() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create(source: "Saved draft")
        let file = session.repository.fileURL(for: id)
        let epoch = store.editorEpoch
        try Data([0xFF]).write(to: file, options: .atomic)

        await confirmation { loadFailed in
            store.onIssue = { issue in
                if case .load = issue { loadFailed() }
            }
            #expect(await store.start())
        }
        store.onIssue = nil
        #expect(store.source == "Saved draft")
        #expect(store.editorEpoch == epoch)

        try session.files.write("Repaired externally", id: id, in: session.repository)
        #expect(await store.start())
        #expect(store.source == "Repaired externally")
    }

    @Test func cancellingARefreshKeepsTheEditorAndItsHistory() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create(source: "Repaired externally")
        try session.files.write("Cancelled external edit", id: id, in: session.repository)
        let epoch = store.editorEpoch

        let refresh = Task { await store.start() }
        refresh.cancel()

        #expect(await !refresh.value)
        #expect(store.source == "Repaired externally")
        #expect(store.editorEpoch == epoch)
    }

    @Test func failedSaveAndUnreadableFolderLeaveTheDraftOpenAndRetryable() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create(source: "Repaired externally")
        let directory = session.repository.notesDirectory
        defer { try? setPermissions(0o755, on: directory) }
        store.updateSource("Draft after a failed save")
        try setPermissions(0o555, on: directory)
        #expect(await !store.flush())
        let epoch = store.editorEpoch

        #expect(await store.start())
        #expect(store.isDirty)
        #expect(store.source == "Draft after a failed save")
        #expect(store.editorEpoch == epoch)

        try setPermissions(0o000, on: directory)
        #expect(await store.start())
        #expect(store.isDirty)
        #expect(store.source == "Draft after a failed save")

        try setPermissions(0o755, on: directory)
        #expect(await store.retrySave())
        #expect(try session.repository.load(id).source == "Draft after a failed save")
    }

    @Test func renamingAnotherNoteFlushesTheActiveDraft() async throws {
        let session = try NoteSession()
        let target = try session.repository.create().id
        _ = try session.repository.create()
        let active = try await session.create()
        session.store.updateSource("draft before rename")

        #expect(await session.store.rename(target, to: "Renamed")?.rawValue == "Renamed.md")
        #expect(try session.savedSource(for: active) == "draft before rename")
    }

    @Test func trashingAnotherNoteFlushesTheActiveDraft() async throws {
        let session = try NoteSession()
        _ = try session.repository.create()
        let target = try session.repository.create().id
        let active = try await session.create()
        session.store.updateSource("draft before trash")

        #expect(await session.store.trash(target))
        #expect(try session.savedSource(for: active) == "draft before trash")
        #expect(session.store.activeID == active)
    }

    @Test func renamingTheActiveNoteCarriesItsDraftToTheNewFile() async throws {
        let session = try NoteSession()
        _ = try session.repository.create(title: "Renamed")
        let id = try await session.create()
        session.store.updateSource("draft before self-rename")

        let renamed = try #require(await session.store.rename(id, to: "Self"))

        #expect(session.store.activeID == renamed)
        #expect(try session.savedSource(for: renamed) == "draft before self-rename")
    }

    @Test func firstLoadOfAnUnreadableNoteCanBeRetried() async throws {
        let session = try NoteSession()
        let id = NoteID(rawValue: "Unreadable.md")
        try FileManager.default.createDirectory(
            at: session.repository.notesDirectory, withIntermediateDirectories: true)
        try Data([0xFF]).write(to: session.repository.fileURL(for: id), options: .atomic)
        #expect(await !session.store.start())
        #expect(!session.store.isLoaded)

        try session.files.write("repaired", id: id, in: session.repository)
        #expect(await session.store.start())
        #expect(session.store.source == "repaired")
    }

    @Test(.timeLimit(.minutes(1)))
    func overlappingFlushesAgreeOnOneSave() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create()
        store.updateSource("concurrent draft")

        try await confirmation { writeStarted in
            var overlapping: Task<Bool, Never>?
            let presenter = NoteWriteObserver(file: session.repository.fileURL(for: id)) {
                writeStarted()
                overlapping = Task.immediate { await store.flush() }
            }
            NSFileCoordinator.addFilePresenter(presenter)
            defer { NSFileCoordinator.removeFilePresenter(presenter) }

            #expect(await store.flush())
            let secondFlush = try #require(overlapping)
            #expect(await secondFlush.value)
        }

        #expect(!store.isDirty)
        #expect(try session.savedSource(for: id) == "concurrent draft")
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditDuringAWriteIsSavedToo() async throws {
        let session = try NoteSession()
        let store = session.store
        let id = try await session.create()
        store.updateSource("first edit")

        await confirmation(expectedCount: 2) { writeStarted in
            let presenter = NoteWriteObserver(file: session.repository.fileURL(for: id)) {
                writeStarted()
                store.updateSource("edit during the write")
            }
            NSFileCoordinator.addFilePresenter(presenter)
            defer { NSFileCoordinator.removeFilePresenter(presenter) }

            #expect(await store.flush())
        }

        #expect(try session.savedSource(for: id) == "edit during the write")
    }

    @Test(.timeLimit(.minutes(1)))
    func relocationWaitsForTheOriginalDraftAndClearsItIfTheNewFolderCannotLoad() async throws {
        let session = try NoteSession(channel: "first")
        let store = session.store
        let first = session.repository
        let second = session.files.repository(in: "second")
        let firstID = NoteID(rawValue: "Plan.md")
        try session.files.write("plan", id: firstID, in: first)
        _ = try second.list()
        try Data([0xFF]).write(to: second.fileURL(for: NoteID(rawValue: "Broken.md")), options: .atomic)
        #expect(await store.start())

        store.updateSource("unsaved plan")
        try setPermissions(0o555, on: first.notesDirectory)
        defer { try? setPermissions(0o755, on: first.notesDirectory) }
        await store.relocate(to: second)
        #expect(store.notesDirectory == first.notesDirectory)
        #expect(store.source == "unsaved plan")

        try setPermissions(0o755, on: first.notesDirectory)
        let issues = NoteLoadIssues()
        store.onIssue = { issue in
            if case .load = issue { issues.count += 1 }
        }
        #expect(await store.retrySave())
        for await count in Observations({ issues.count }) where count > 0 { break }
        try Task.checkCancellation()

        #expect(try session.savedSource(for: firstID) == "unsaved plan")
        #expect(store.notesDirectory == second.notesDirectory)
        #expect(store.activeID == nil)
    }

    private func setPermissions(_ permissions: Int, on directory: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: directory.path)
    }
}

@MainActor
private final class NoteSession {
    let files: NoteFiles
    let repository: NotesRepository
    let store: NotesStore
    private let selected = NoteSelection()

    var selection: NoteID? { selected.value.withLock { $0 } }

    init(channel: String? = nil) throws {
        files = try NoteFiles()
        repository = files.repository(in: channel)
        let selection = selected
        store = NotesStore(
            repository: repository, loadSelection: { selection.value.withLock { $0 } },
            saveSelection: { id in selection.value.withLock { $0 = id } })
    }

    isolated deinit {
        store.stop()
    }

    func create(source: String = "") async throws -> NoteID {
        try #require(await store.create(source: source))
        return try #require(store.activeID)
    }

    func savedSource(for id: NoteID) throws -> String {
        try String(contentsOf: repository.fileURL(for: id), encoding: .utf8)
    }
}

private final class NoteSelection: Sendable {
    let value = Mutex<NoteID?>(nil)
}

@Observable
private final class NoteLoadIssues {
    var count = 0
}

private nonisolated final class NoteWriteObserver: NSObject, NSFilePresenter, Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onWrite: @MainActor @Sendable () -> Void

    init(file: URL, onWrite: @escaping @MainActor @Sendable () -> Void) {
        presentedItemURL = file
        self.onWrite = onWrite
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    func relinquishPresentedItem(toWriter writer: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
        Task { @MainActor in
            onWrite()
            writer(nil)
        }
    }
}
