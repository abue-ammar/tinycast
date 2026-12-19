import CoreGraphics
import Foundation
import Testing
@testable import Tinycast

extension NotesSuite {
    @MainActor
    @Suite("Model")
    struct NotesTests {
        @Test func findsAnExistingFloatingNoteInItsChannel() throws {
            let files = try NoteFiles()
            let stable = files.repository(in: "com.abueammar.tinycast")
            let development = files.repository(in: "com.abueammar.tinycast.dev")
            let id = NoteID(rawValue: "Floating Note.md")
            try files.write("existing", id: id, in: stable)

            let (_, document) = try stable.load(preferredID: nil)

            #expect(document?.id == id)
            #expect(document?.source == "existing")
            #expect(
                stable.notesDirectory.standardizedFileURL != development.notesDirectory.standardizedFileURL)
        }

        @Test func openingAnEmptyCollectionCreatesNoNote() throws {
            let files = try NoteFiles()
            let repository = files.repository(in: "com.abueammar.tinycast.empty")

            let (summaries, document) = try repository.load(preferredID: nil)

            #expect(summaries.isEmpty)
            #expect(document == nil)
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: repository.notesDirectory.path).isEmpty)
        }

        @Test func defaultTitlesClaimTheNextFreeFilename() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            #expect(try repository.create().id.rawValue == "Untitled.md")
            #expect(try repository.create().id.rawValue == "Untitled 2.md")
        }

        @Test func titleCollisionsIgnoreCaseAndAccentsOnCreateAndRename() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            _ = try repository.create()
            let second = try repository.create()
            _ = try repository.create(title: "Plan")
            #expect(try repository.create(title: "plán").id.rawValue == "plán 2.md")
            #expect(try repository.rename(id: second.id, title: "Plan").rawValue == "Plan 3.md")
        }

        @Test func renamePreservesChangesInCaseAndAccents() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            let original = try repository.create(title: "Plan 3")
            let recased = try repository.rename(id: original.id, title: "PLAN 3")
            #expect(recased.rawValue == "PLAN 3.md")

            let accented = try repository.rename(id: recased, title: "Plán 3")
            #expect(accented.rawValue == "Plán 3.md")
            #expect(try repository.rename(id: accented, title: "Plán 3") == accented)
            #expect(try !repository.list().contains { $0.id == original.id })
        }

        @Test func pathFormingTitleIsRejected() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            #expect(throws: NotesRepository.Failure.invalidTitle("../escape")) {
                try repository.create(title: "../escape")
            }
        }

        @Test func savesExactMarkdownAndReplacesAnExternalEdit() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            let id = try repository.create().id
            let source = "# Heading\n\nLiteral **Markdown** and café snow\n"
            try repository.save(id: id, source: source)
            #expect(try repository.load(id).source == source)

            try Data("external".utf8).write(to: repository.fileURL(for: id), options: .atomic)
            try repository.save(id: id, source: source)
            #expect(try repository.load(id).source == source)
        }

        @Test func createsANoteWithItsInitialSource() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            let id = try repository.create(source: "Call Sam ☎️\n").id
            #expect(try repository.load(id).source == "Call Sam ☎️\n")
        }

        @Test func searchesBodyTextAndRanksTitlesFirstWithinTheLimit() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            let untitled = try repository.create(source: "# Heading\n\nLiteral **Markdown** and café snow\n")
            _ = try repository.create(title: "Plan")
            _ = try repository.create(title: "plán")
            _ = try repository.create(title: "Plán 3")
            _ = try repository.create(title: "Other", source: "Plan")
            let summaries = try repository.list()

            let bodyMatches = repository.search(
                NoteSearch.Query("cafe snow"), summaries: summaries, limit: 10)
            #expect(bodyMatches.contains { $0.id == untitled.id })

            let titleMatches = repository.search(NoteSearch.Query("Plan"), summaries: summaries, limit: 1)
            #expect(titleMatches.count == 1)
            #expect(titleMatches.first?.summary.title.hasPrefix("Plan") == true)
        }

        @Test func deletionUsesTheInjectedTrash() throws {
            let files = try NoteFiles()
            let repository = files.repository(in: "com.abueammar.tinycast")
            let id = try repository.create(title: "Plan").id

            try repository.trash(id: id)

            #expect(FileManager.default.fileExists(atPath: files.trashed(id).path))
        }

        @Test func escapingSymlinkCannotBeLoadedOrListed() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            _ = try repository.list()
            let outside = files.root.appendingPathComponent("outside.md")
            try Data("outside".utf8).write(to: outside)
            let id = NoteID(rawValue: "Linked.md")
            let link = repository.fileURL(for: id)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

            #expect(throws: NotesRepository.Failure.invalidLocation(link)) { try repository.load(id) }
            #expect(try !repository.list().contains { $0.id == id })
        }

        @Test(arguments: [
            ("", 0), ("  \n\t \n", 0),
            ("# Plan\n- **bold** and _italic_ — don't stop.\n- [ ] task", 7),
            ("café naïve 42 3.14", 4)
        ])
        func countsWordsInSource(source: String, count: Int) async {
            #expect(await NoteWordCount.count(in: source) == count)
        }

        @Test func segmentsTextWithoutSpaces() async {
            #expect(await NoteWordCount.count(in: "我今天去商店买东西") > 1)
        }

        @Test func localizedUntitledNameKeepsItsSuffix() {
            #expect(NoteTitle.displayName("Untitled 12") == String(localized: "Untitled") + " 12")
        }

        @Test(arguments: ["Untitled notes", "Plan"])
        func displayKeepsUserTitles(title: String) {
            #expect(NoteTitle.displayName(title) == title)
        }

        @Test(arguments: [
            ("Untitled", true), ("Untitled 12", true), ("Plan", false), ("untitled", false),
            ("Untitled notes", false), ("Untitled 2b", false)
        ])
        func onlyDefaultNamesAreUnnamed(title: String, unnamed: Bool) {
            #expect(NoteTitle.isUnnamed(title) == unnamed)
        }

        @Test(
            arguments: [
                ("#  Groceries \n\nmilk", "Groceries"), ("- [ ] Groceries\n- [x] milk", "Groceries"),
                ("\n \t \n  café snow\nmore", "café snow"), ("####### seven\n", "####### seven"),
                ("#tag", "#tag"), ("", nil), ("\n  \n\t\n", nil), ("- [ ] Buy milk", "Buy milk"),
                ("  * errands\n", "errands"), ("> quoted words", "quoted words"),
                ("Buy **milk** now", "Buy milk now"), ("[Plan](https://a.com) v2", "Plan v2"),
                ("---\n```swift\nlet x = 1\n```", "let x = 1")
            ] as [(String, String?)])
        func derivesTitleFromVisibleFirstLine(source: String, title: String?) {
            #expect(NoteTitle.firstLine(of: source) == title)
        }

        @Test func derivedTitleFitsOneRow() {
            #expect(NoteTitle.firstLine(of: String(repeating: "a", count: 400))?.count == 120)
        }

        @Test func unnamedNotesKeepTheirFilenameAndSearchByDerivedTitle() throws {
            let files = try NoteFiles()
            let repository = files.repository()
            let unnamed = try repository.create(source: "# Groceries\n\nmilk\n").id
            let named = try repository.create(title: "Plan", source: "# Ignored heading\n").id

            let summaries = try repository.list()
            let derived = try #require(summaries.first { $0.id == unnamed })
            #expect(derived.displayTitle == "Groceries")
            #expect(derived.title == "Untitled")
            let explicit = try #require(summaries.first { $0.id == named })
            #expect(explicit.firstLine == nil)
            #expect(explicit.displayTitle == "Plan")

            let fuzzy = repository.search(NoteSearch.Query("Grcrs"), summaries: summaries, limit: 10)
            #expect(fuzzy.map(\.id) == [unnamed])

            let renamed = try repository.rename(id: unnamed, title: "Shopping")
            let renamedSummary = try #require(repository.list().first { $0.id == renamed })
            #expect(renamedSummary.firstLine == nil)
        }

        @Test func switcherCommitsARenameOnlyOnce() {
            let id = NoteID(rawValue: "Project.md")
            var rename = NoteSwitcherRenameState()
            #expect(!rename.isActive)
            rename.begin(id: id, title: "Project")
            #expect(rename.id == id)
            #expect(rename.draft == "Project")
            rename.updateDraft("Project plan")

            let committed = rename.commit()

            #expect(committed?.id == id)
            #expect(committed?.title == "Project plan")
            #expect(!rename.isActive)
            #expect(rename.commit() == nil)
        }

        @Test(arguments: [
            ("Second.md", ["First.md", "Second.md", "Third.md"], "Third.md"),
            ("Third.md", ["First.md", "Second.md", "Third.md"], "Second.md"),
            ("First.md", ["First.md"], "Untitled.md")
        ])
        func switcherSelectsTheNearestRemainingRow(removed: String, rows: [String], expected: String) {
            let replacement = NoteSwitcherSelection.replacement(
                afterRemoving: NoteID(rawValue: removed), from: rows.map(NoteID.init(rawValue:)),
                fallback: NoteID(rawValue: "Untitled.md"))
            #expect(replacement?.rawValue == expected)
        }

        private nonisolated static let visible = CGRect(x: 0, y: 50, width: 1440, height: 850)
        private nonisolated static let external = CGRect(x: -1920, y: 30, width: 1880, height: 1020)
        private nonisolated static let window = CGRect(x: 100, y: 100, width: 440, height: 312)
        private nonisolated static let highWindow = CGRect(x: 100, y: 500, width: 440, height: 180)

        @Test(arguments: [
            (window, visible, CGRect(x: 960, y: 548, width: 440, height: 312)),
            (window, external, CGRect(x: -520, y: 698, width: 440, height: 312)),
            (
                CGRect(x: 0, y: 0, width: 1420, height: 830), visible,
                CGRect(x: 0, y: 50, width: 1420, height: 830)
            ),
            (
                CGRect(x: 0, y: 0, width: 1600, height: 1000), visible,
                CGRect(x: -160, y: -100, width: 1600, height: 1000)
            )
        ])
        func placesWindowInTheDisplaysTopRight(window: CGRect, screen: CGRect, expected: CGRect) {
            #expect(NoteWindowPlacement.topRight(window, in: screen, inset: 40) == expected)
        }

        @Test(
            arguments: [
                (highWindow, 300, visible, CGRect(x: 100, y: 380, width: 440, height: 300)),
                (window, 500, visible, CGRect(x: 100, y: 50, width: 440, height: 500)),
                (highWindow, 2_000, visible, CGRect(x: 100, y: 50, width: 440, height: 850)),
                (
                    CGRect(x: 100, y: 1_000, width: 440, height: 312), 2_000,
                    CGRect(x: 0, y: 0, width: 2_560, height: 1_400),
                    CGRect(x: 100, y: 452, width: 440, height: 860)
                ),
                (window, 200, visible, CGRect(x: 100, y: 212, width: 440, height: 200)),
                (window, 40, visible, CGRect(x: 100, y: 232, width: 440, height: 180)),
                (
                    CGRect(x: -900, y: 700, width: 500, height: 180), 300.2, external,
                    CGRect(x: -900, y: 579, width: 500, height: 301)
                )
            ] as [(CGRect, CGFloat, CGRect, CGRect)])
        func fitsTheRequestedHeightWithinTheScreenAndSizeLimits(
            window: CGRect, height: CGFloat, screen: CGRect, expected: CGRect
        ) {
            #expect(
                NoteWindowPlacement.fitting(window, toHeight: height, within: 180...860, in: screen)
                    == expected)
        }
    }
}

@MainActor
struct NoteFiles {
    private let scratch: ScratchDirectory
    private let trash: URL

    var root: URL { scratch.url }

    init() throws {
        scratch = try ScratchDirectory()
        trash = scratch.url.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    }

    func repository(in channel: String? = nil) -> NotesRepository {
        let support = channel.map { root.appendingPathComponent($0, isDirectory: true) } ?? root
        let trash = trash
        let directory = support.appending(path: "Notes", directoryHint: .isDirectory)
        return NotesRepository(notesDirectory: directory) { url in
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }
    }

    func trashed(_ id: NoteID) -> URL {
        trash.appendingPathComponent(id.rawValue)
    }

    func write(_ source: String, id: NoteID, in repository: NotesRepository) throws {
        try FileManager.default.createDirectory(
            at: repository.notesDirectory, withIntermediateDirectories: true)
        try source.write(to: repository.fileURL(for: id), atomically: true, encoding: .utf8)
    }
}
