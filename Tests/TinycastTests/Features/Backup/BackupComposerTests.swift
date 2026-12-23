import Foundation
import SQLite3
import Testing

@testable import Tinycast

extension BackupSuite {
    @MainActor
    @Suite("Composition")
    struct BackupComposerTests {
        private let scratch: ScratchDirectory
        private var root: URL { scratch.url }
        private var bundle: BackupBundle { BackupBundle(root: root.appending(path: "staging")) }

        init() throws {
            scratch = try ScratchDirectory("backup-composition")
        }

        @Test func anUnavailableQuicklinkLibraryCannotProduceAReplacement() throws {
            try Data("broken".utf8).write(to: root.appending(path: "quicklinks.sqlite3"))
            let store = QuicklinkStore(directory: root)
            store.load()
            try #require(!store.isAvailable)

            var backup = SettingsBackup()
            #expect(throws: QuicklinkError.storageUnavailable) {
                try backup.gatherQuicklinks(from: store)
            }
            #expect(backup.quicklinks == nil)
        }

        @Test func anEmptyQuicklinkLibraryStillProducesAnEmptyReplacement() throws {
            let store = QuicklinkStore(directory: root)
            store.load()
            var backup = SettingsBackup()
            try backup.gatherQuicklinks(from: store)
            let slice = try #require(backup.slice(for: .quicklinks))
            let plan = BackupComposer.Plan(
                categories: [.quicklinks], appVersion: "1",
                files: [.quicklinks: .init(data: try slice.encoded(), count: slice.contentCount)])

            let result = try BackupComposer.write(plan, into: bundle)
            #expect(result.manifest.categories == [.quicklinks])
            #expect(SettingsBackup.read(.quicklinks, from: bundle)?.quicklinks == [])
        }

        @Test func markdownArchivesContainOnlyVisibleRegularFilesAndResolveLinkedDocuments() async throws {
            let folder = root.appending(path: "library")
            let nested = folder.appending(path: "Folder.md")
            let manager = FileManager.default
            try manager.createDirectory(at: nested, withIntermediateDirectories: true)
            try Data("unrelated".utf8).write(to: nested.appending(path: "private.txt"))
            try Data("hidden".utf8).write(to: folder.appending(path: ".hidden.md"))
            try Data("lowercase".utf8).write(to: folder.appending(path: "Visible.md"))
            try Data("uppercase".utf8).write(to: folder.appending(path: "Upper.MD"))
            let library = NotesRepository(notesDirectory: folder)
            let meeting = try library.create(title: "Meeting: Friday", source: "colon")
            let path = try library.create(title: "Path\\Example", source: "backslash")
            let target = root.appending(path: "target.txt")
            try Data("linked".utf8).write(to: target)
            try manager.createSymbolicLink(
                at: folder.appending(path: "Linked.Md"), withDestinationURL: target)
            try manager.createSymbolicLink(at: folder.appending(path: "Alias.md"), withDestinationURL: nested)
            let plan = BackupComposer.Plan(
                categories: [.notes, .snippets], appVersion: "1",
                snippetsDirectory: folder, notesDirectory: folder)
            _ = try BackupComposer.write(plan, into: bundle)
            let archive = root.appending(path: "backup.tinycast")
            try BackupArchive.seal(directory: bundle.root, into: archive)
            let opened = BackupBundle(root: root.appending(path: "open"))
            try BackupArchive.open(file: archive, into: opened.root)

            let manifest = try opened.readManifest()
            let expected = ["Linked.Md", "Meeting: Friday.md", "Path\\Example.md", "Upper.MD", "Visible.md"]
            for category in [BackupCategory.notes, .snippets] {
                let files = try manager.contentsOfDirectory(atPath: opened.location(of: category).path)
                #expect(files.sorted() == expected)
                #expect(manifest.count(category) == expected.count)
            }
            let notes = NotesRepository(notesDirectory: root.appending(path: "restored-notes"))
            let incoming = await BackupApplier.readNotes(opened)
            #expect(try notes.importNotes(incoming) == expected.count)
            #expect(try notes.load(meeting.id) == meeting)
            #expect(try notes.load(path.id) == path)
            #expect(try notes.load(NoteID(rawValue: "Upper.md")).source == "uppercase")
            #expect(try notes.load(NoteID(rawValue: "Linked.md")).source == "linked")

            let snippets = SnippetRepository(applicationSupportRoot: root)
            let parsed = await BackupApplier.readSnippets(opened)
            _ = try snippets.importSnippets(parsed)
            #expect(
                try snippets.load().records.map(\.snippet.text).sorted() == [
                    "backslash", "colon", "linked", "lowercase", "uppercase"
                ])
        }

        @Test func aLargeNoteReadYieldsTheMainActorBeforePublishing() async throws {
            try bundle.prepare([.notes])
            let body = String(repeating: "notes\n", count: 10_000)
            for index in 0..<48 {
                try bundle.write(Data(body.utf8), to: bundle.notesDirectory.appending(path: "\(index).md"))
            }
            var documents: [NotesRepository.Incoming]?
            let reading = Task.immediate { @MainActor in
                documents = await BackupApplier.readNotes(bundle)
            }
            #expect(documents == nil)
            await reading.value
            let restored = try #require(documents)
            #expect(restored.count == 48)
            #expect(restored.allSatisfy { $0.source == body })
        }

        @Test func anUnreadableFolderFailsExport() throws {
            let path = root.appending(path: "not-a-folder")
            try Data().write(to: path)
            let plan = BackupComposer.Plan(categories: [.notes], appVersion: "1", notesDirectory: path)
            #expect(throws: (any Error).self) { try BackupComposer.write(plan, into: bundle) }
            #expect(!FileManager.default.fileExists(atPath: bundle.manifestURL.path))
        }

        @Test func anAbsentCustomFolderFailsExport() throws {
            let plan = BackupComposer.Plan(
                categories: [.snippets], appVersion: "1", snippetsDirectory: root.appending(path: "missing"))
            #expect(throws: (any Error).self) { try BackupComposer.write(plan, into: bundle) }
        }

        @Test func anUnreadableClipboardDatabaseFailsExport() throws {
            let database = root.appending(path: "broken.sqlite3")
            try Data("broken".utf8).write(to: database)
            let plan = BackupComposer.Plan(
                categories: [.clipboard], appVersion: "1", clipboardDatabase: database)
            #expect(throws: BackupComposer.ExportError.clipboardUnavailable) {
                try BackupComposer.write(plan, into: bundle)
            }
            #expect(!FileManager.default.fileExists(atPath: bundle.manifestURL.path))
        }

        @Test func unusedDefaultFoldersAndReadableEmptyLibrariesAreExportedAsEmpty() throws {
            let store = ClipboardStore(directory: root)
            let notes = root.appending(path: "Notes")
            let snippets = root.appending(path: "Snippets")
            try FileManager.default.createDirectory(at: snippets, withIntermediateDirectories: true)
            let plan = BackupComposer.Plan(
                categories: [.notes, .snippets, .clipboard], appVersion: "1",
                clipboardDatabase: store.dbURL, snippetsDirectory: snippets, notesDirectory: notes,
                defaultFolders: [.notes])

            let result = try BackupComposer.write(plan, into: bundle)
            #expect(result.manifest.counts == ["notes": 0, "snippets": 0, "clipboard": 0])
            #expect(!FileManager.default.fileExists(atPath: notes.path))
        }

        @Test(arguments: [[ClipboardItem.Kind.file], [.image], [.file, .image]])
        func missingClipboardFilesAndImagesAreReportedAsUnavailableItems(_ kinds: [ClipboardItem.Kind]) throws
        {
            let store = ClipboardStore(directory: root)
            let target = root.appending(path: "kept.txt")
            try Data("not exported".utf8).write(to: target)
            store.addFiles([target.path], sourceBundleID: nil)
            let missing = root.appending(path: "missing").path
            let clips = kinds.map {
                $0 == .file
                    ? ClipboardItem(filePath: missing, sourceBundleID: nil)
                    : ClipboardItem(imagePath: missing, sourceBundleID: nil)
            }
            try #require(ClipboardStore.importStoredItems(inDatabaseAt: store.dbURL, clips) == kinds.count)
            let plan = BackupComposer.Plan(
                categories: [.clipboard], appVersion: "1", clipboardDatabase: store.dbURL)

            let result = try BackupComposer.write(plan, into: bundle)
            #expect(result.unavailableClips == kinds.count)
            #expect(result.manifest.count(.clipboard) == 1)
            #expect(Array(bundle.clipboardItems()).map(\.text) == [target.path])
            let message = BackupActions.exportText(result)
            #expect(message.contains("unavailable"))
            #expect(!message.contains("image"))
        }

        @Test func aRejectedImageRollsBackTheBatchAndReportsTheFailure() async throws {
            let store = ClipboardStore(directory: root)
            var db: OpaquePointer?
            defer { sqlite3_close_v2(db) }
            try #require(sqlite3_open_v2(store.dbURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
            let sql = """
                CREATE TRIGGER reject_image BEFORE INSERT ON items WHEN NEW.kind = 'image'
                BEGIN SELECT RAISE(ABORT, 'image refused'); END
                """
            try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
            try bundle.prepare([.clipboard])
            try Data("png".utf8).write(to: bundle.clipboardImagesDirectory.appending(path: "reject.png"))
            let writer = try bundle.clipboardWriter()
            try writer.write(
                .init(
                    kind: .text, text: "earlier", imageName: nil, createdAt: .now, sourceBundleID: nil,
                    pinnedAt: nil))
            try writer.write(
                .init(
                    kind: .image, text: nil, imageName: "reject.png", createdAt: .now, sourceBundleID: nil,
                    pinnedAt: nil))

            let count = await BackupApplier.importClipboard(bundle, into: store)
            var summary = BackupApplier.Summary()
            summary.recordClipboardImport(count)
            #expect(count == nil)
            store.load()
            #expect(store.items.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.imagesDir.path).isEmpty)
            let report = BackupActions.report(summary)
            #expect(report.skipped.map(\.reason) == ["Couldn't import Clipboard History."])
            #expect(report.message == BackupActions.nothingImportedText)
        }
    }
}
