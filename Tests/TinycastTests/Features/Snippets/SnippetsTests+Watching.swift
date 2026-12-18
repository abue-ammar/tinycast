import Foundation
import Observation
import Testing

@testable import Tinycast

extension SnippetsTests {
    @Test func startingTheStorePublishesOneReadySnapshot() async throws {
        let library = try WatchedLibrary()
        await library.store.start()

        #expect(library.store.state == .ready)
        #expect(library.store.snippets.isEmpty)
        #expect(library.snapshots.count == 1)
    }

    @Test func watcherFollowsExternalCreationReplacementAndInPlaceEdits() async throws {
        let library = try WatchedLibrary()
        await library.store.start()
        let external = try library.write("external.md", name: "External", text: "One")
        try await library.awaitText("One", at: external)
        #expect(library.store.record(id: external.path)?.snippet.text == "One")

        _ = try library.write("external.md", name: "External", text: "Two")
        try await library.awaitText("Two", at: external)
        #expect(library.store.record(id: external.path)?.snippet.text == "Two")

        let handle = try FileHandle(forWritingTo: external)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        let source = SnippetMarkdownSerializer.serialize(Snippet(name: "External", text: "Three"))
        try handle.write(contentsOf: Data(source.utf8))
        try handle.close()

        try await library.awaitText("Three", at: external)
        #expect(library.store.record(id: external.path)?.snippet.text == "Three")
    }

    @Test func watcherRearmsAfterDirectoryReplacementAndRenameAway() async throws {
        let library = try WatchedLibrary()
        await library.store.start()
        let external = try library.write("external.md", name: "External", text: "Three")
        try await library.awaitText("Three", at: external)
        let directory = library.repository.snippetsDirectory
        let parent = library.repository.channelDirectory
        let replacement = parent.appending(path: ".watcher-replacement", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
        _ = try library.write("replacement.md", name: "Replacement", text: "Directory", in: replacement)
        _ = try FileManager.default.replaceItemAt(
            directory, withItemAt: replacement, backupItemName: nil, options: [])

        let installed = directory.appending(path: "replacement.md")
        try await library.awaitText("Directory", at: installed)
        #expect(library.store.snippets.map(\.id) == [installed.path])

        let moved = parent.appending(path: ".watcher-renamed-away", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: directory, to: moved)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recreated = try library.write("recreated.md", name: "Recreated", text: "Newest")

        try await library.awaitText("Newest", at: recreated)
        #expect(library.store.snippets.map(\.id) == [recreated.path])
        #expect(library.store.record(id: recreated.path)?.snippet.text == "Newest")
        try FileManager.default.removeItem(at: moved)
    }

    @Test func removingAnInitializedDirectoryRecreatesItEmptyAndKeepsWatching() async throws {
        let library = try WatchedLibrary()
        await library.store.start()
        let previous = try library.write("recreated.md", name: "Recreated", text: "Newest")
        try await library.awaitText("Newest", at: previous)

        let directory = library.repository.snippetsDirectory
        try FileManager.default.removeItem(at: directory)
        for await ready in Observations({
            library.store.state == .ready && library.store.snippets.isEmpty
        }) where ready { break }
        try Task.checkCancellation()
        #expect(library.store.state == .ready)
        #expect(library.store.snippets.isEmpty)
        #expect(FileManager.default.fileExists(atPath: directory.path))

        let after = try library.write("after-delete.md", name: "After Delete", text: "Rearmed")
        try await library.awaitText("Rearmed", at: after)
        #expect(library.store.record(id: after.path)?.snippet.text == "Rearmed")
    }

    @Test func burstRestartsTheDebounceAndPublishesAllThreeFilesOnce() async throws {
        let clock = ControlledWaits()
        let library = try WatchedLibrary(waitBeforeReload: clock.suspend)
        await library.store.start()
        var waits = clock.waits.makeAsyncIterator()
        let arm = try #require(await waits.next())
        let initial = try #require(library.store.reloadTask)
        arm.release()
        await initial.value
        let snapshotsBefore = library.snapshots.count

        _ = try library.write("burst-0.md", name: "Burst 0", text: "0")
        let first = try #require(await waits.next())
        let pending = try #require(library.store.reloadTask)
        #expect(first.duration == .milliseconds(150))
        #expect(library.snapshots.count == snapshotsBefore)
        for index in 1..<3 {
            _ = try library.write("burst-\(index).md", name: "Burst \(index)", text: "\(index)")
        }

        let second = try #require(await waits.next())
        #expect(second.duration == .milliseconds(150))
        #expect(pending.isCancelled)
        await pending.value
        #expect(library.snapshots.count == snapshotsBefore)
        clock.releaseAll()
        for await count in Observations({ library.store.snippets.count }) where count == 3 { break }
        try Task.checkCancellation()

        #expect(library.snapshots.count == snapshotsBefore + 1)
        #expect(library.store.snippets.map(\.snippet.name) == ["Burst 0", "Burst 1", "Burst 2"])
    }

    @Test func browserFiltersThenSortsPinnedSnippetsBeforeNames() async throws {
        let library = try WatchedLibrary()
        _ = try library.repository.create(Snippet(name: "After Delete", text: "Rearmed"))
        for index in 0..<3 {
            _ = try library.repository.create(Snippet(name: "Burst \(index)", text: "\(index)"))
        }
        await library.store.start()
        var pinned = try #require(library.store.snippets.first { $0.snippet.name == "Burst 2" })
        pinned.snippet.isPinned = true
        _ = try await library.store.save(pinned)

        #expect(
            library.store.browserRows(matching: "").map(\.snippet.name) == [
                "Burst 2", "After Delete", "Burst 0", "Burst 1"
            ])
        #expect(
            library.store.browserRows(matching: " burst ").map(\.snippet.name) == [
                "Burst 2", "Burst 0", "Burst 1"
            ])
    }

    @Test func watcherPublishesCorruptFileIssuesAlongsideValidSnippets() async throws {
        let library = try WatchedLibrary()
        await library.store.start()
        let valid = try library.write("after-delete.md", name: "After Delete", text: "Rearmed")
        try await library.awaitText("Rearmed", at: valid)
        let corrupt = library.repository.snippetsDirectory.appending(path: "corrupt.md")
        try "---\nname: invalid\n---\n".write(to: corrupt, atomically: true, encoding: .utf8)

        for await issues in Observations({ library.store.issues }) where !issues.isEmpty { break }
        try Task.checkCancellation()
        #expect(library.store.issues.contains { $0.fileURL.lastPathComponent == "corrupt.md" })
        #expect(library.store.record(id: valid.path) != nil)
    }

    @Test func stopCancelsPendingWorkAndRetryCannotRestartWatching() async throws {
        let clock = ControlledWaits()
        let library = try WatchedLibrary(waitBeforeReload: clock.suspend)
        await library.store.start()
        var waits = clock.waits.makeAsyncIterator()
        let pending = try #require(await waits.next())
        let reload = try #require(library.store.reloadTask)
        let snapshots = library.snapshots

        library.store.stop()
        library.store.retry()
        let stopped = try library.write("stopped.md", name: "Stopped", text: "Ignored")
        #expect(reload.isCancelled)
        pending.release()
        await reload.value

        #expect(library.store.reloadTask == nil)
        #expect(library.snapshots == snapshots)
        #expect(library.store.record(id: stopped.path) == nil)
    }

    @MainActor
    private final class WatchedLibrary {
        private let scratch: ScratchDirectory
        let repository: SnippetRepository
        let store: SnippetsStore
        private(set) var snapshots: [SnippetRepository.Snapshot] = []

        init(
            waitBeforeReload: @escaping @MainActor (Duration) async throws -> Void = {
                try await Task.sleep(for: $0)
            }
        ) throws {
            scratch = try ScratchDirectory("snippet-watcher")
            repository = SnippetRepository(
                bundleIdentifier: "com.example.watcher", applicationSupportRoot: scratch.url)
            store = SnippetsStore(repository: repository, waitBeforeReload: waitBeforeReload)
            store.onSnapshot = { [weak self] in self?.snapshots.append($0) }
        }

        isolated deinit { store.stop() }

        func write(_ file: String, name: String, text: String, in directory: URL? = nil) throws -> URL {
            let url = (directory ?? repository.snippetsDirectory).appending(path: file)
            try SnippetMarkdownSerializer.serialize(Snippet(name: name, text: text))
                .write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        func awaitText(_ text: String, at file: URL) async throws {
            for await value in Observations({ self.store.record(id: file.path)?.snippet.text })
            where value == text { break }
            try Task.checkCancellation()
        }
    }
}
