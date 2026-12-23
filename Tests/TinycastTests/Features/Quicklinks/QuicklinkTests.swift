import Foundation
import SQLite3
import SwiftUI
import Testing

@testable import Tinycast

extension QuicklinksSuite {
    @MainActor
    @Suite("Links")
    struct QuicklinkTests {
        /// Injected everywhere a path is resolved, so no expectation depends on the machine.
        nonisolated static let home = "/Users/tinycast-tests"

        let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("quicklinks")
        }

        enum Destination: Sendable {
            case web(String), deeplink(String), network(String), path(String)

            func resolved() throws -> QuicklinkDestination {
                switch self {
                case .web(let url): .web(try #require(URL(string: url)))
                case .deeplink(let url): .deeplink(try #require(URL(string: url)))
                case .network(let url): .network(try #require(URL(string: url)))
                case .path(let path): .path(path)
                }
            }
        }

        // MARK: - Destination detection

        @Test(arguments: [
            ("https://example.com", Destination.web("https://example.com")),
            ("http://example.com/a", .web("http://example.com/a")),
            ("example.com/search?q=1", .web("https://example.com/search?q=1")),
            ("sub.example.co.uk", .web("https://sub.example.co.uk")),
            ("example.com:8080/x", .web("https://example.com:8080/x")),
            ("spotify://track/1", .deeplink("spotify://track/1")),
            ("shortcuts://run-shortcut?name=Focus", .deeplink("shortcuts://run-shortcut?name=Focus")),
            ("mailto:someone@example.com", .deeplink("mailto:someone@example.com")),
            ("smb://server/share", .network("smb://server/share")),
            ("afp://server/share", .network("afp://server/share")),
            ("http://example.com/a b", .web("http://example.com/a%20b")),
            ("https://example.com/a%20b", .web("https://example.com/a%20b")),
            ("/tmp", .path("/tmp")),
            ("~/Downloads", .path(home + "/Downloads")),
            ("~", .path(home)),
            ("  ~/Projects/Tinycast  ", .path(home + "/Projects/Tinycast")),
            ("file:///Users/x/notes.md", .path("/Users/x/notes.md"))
        ])
        func aLinkResolvesToItsDestination(_ link: String, _ expected: Destination) throws {
            #expect(QuicklinkDestination.detect(link, homeDirectory: Self.home) == (try expected.resolved()))
        }

        @Test(arguments: ["", "   ", "not a url", "{argument}", "1.5", "C:/Users/x"])
        func aLinkThatNamesNoPlaceResolvesToNothing(_ link: String) {
            #expect(QuicklinkDestination.detect(link, homeDirectory: Self.home) == nil)
        }

        @Test func aTrailingSlashOnTheHomeDirectoryDoesNotDoubleUp() {
            #expect(
                QuicklinkDestination.detect("~/Downloads", homeDirectory: "/Users/other/")
                    == .path("/Users/other/Downloads"))
        }

        @Test(arguments: [
            ("https://x.com/?q={argument}", true),
            ("spotify://search/{argument}", true),
            ("~/Notes/{date}.md", false),
            ("/tmp/{argument}", false)
        ])
        func onlyAValueGoingIntoAURLIsEncoded(_ link: String, _ encodes: Bool) {
            #expect(QuicklinkDestination.usesURLEncoding(link, homeDirectory: Self.home) == encodes)
        }

        @Test(arguments: [
            ("https://x.com/?q={argument}", true),
            ("https://x.com/?q=1", false),
            ("https://x.com/{unterminated", false)
        ])
        func onlyAClosedTokenIsAPlaceholder(_ link: String, _ contains: Bool) {
            #expect(QuicklinkDestination.containsPlaceholder(link) == contains)
        }

        // MARK: - Model

        @Test func pinsLeadInPinOrderThenTheRestSortByNameIgnoringCase() {
            let base = Date(timeIntervalSince1970: 1_000)
            var pinnedLate = Self.link("Late Pin")
            pinnedLate.pinnedAt = base.addingTimeInterval(60)
            var pinnedEarly = Self.link("Early Pin")
            pinnedEarly.pinnedAt = base
            let sorted = [Self.link("Zulu"), Self.link("alpha"), pinnedLate, pinnedEarly].sorted(
                by: Quicklink.precedes)
            #expect(sorted.map(\.name) == ["Early Pin", "Late Pin", "alpha", "Zulu"])
        }

        // MARK: - Editor

        static let now = Date(timeIntervalSince1970: 1_000)

        @Test func aNewEditorCannotSaveAndKeepsTheQuicklinkDefaults() {
            let editor = QuicklinkEditorSession(quicklink: nil)
            #expect(!editor.canSave)
            #expect(editor.showsInRootSearch)
            #expect(!editor.isPinned)
            #expect(editor.iconSymbol == nil)
            #expect(editor.openWithBundleID == nil)
        }

        @Test func aNamedDestinationCanSaveUnderOneIdentityUntilSaved() {
            let editor = Self.githubEditor()
            #expect(editor.canSave)
            #expect(editor.draft(now: Self.now).id == editor.id)
        }

        @Test func theEditorLeavesNormalisationToTheStore() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let saved = try store.add(Self.githubEditor().draft(now: Self.now))
            #expect(saved.name == "GitHub")
            #expect(saved.link == "https://github.com")
        }

        @Test func aWhitespaceOnlyNameOrDestinationCannotSave() {
            let editor = Self.githubEditor()
            editor.name = " \n"
            #expect(!editor.canSave)
            editor.name = "GitHub"
            editor.link = " \n"
            #expect(!editor.canSave)
        }

        @Test func openingAnEditorDoesNotChangeTheQuicklink() {
            #expect(QuicklinkEditorSession(quicklink: Self.original).draft(now: Self.now) == Self.original)
        }

        @Test func editingPreservesIdentityEnabledStateCreationAndPinAndCarriesEachOption() {
            let editor = QuicklinkEditorSession(quicklink: Self.original)
            editor.name = "Edited"
            editor.link = "https://example.com/{argument}"
            editor.iconSymbol = "globe"
            editor.openWithBundleID = nil
            editor.showsInRootSearch = true
            let edited = editor.draft(now: Self.now.addingTimeInterval(60))
            #expect(edited.id == Self.original.id)
            #expect(edited.entryID == Self.original.entryID)
            #expect(!edited.isEnabled)
            #expect(edited.createdAt == Self.original.createdAt)
            #expect(edited.pinnedAt == Self.original.pinnedAt)
            #expect(edited.name == "Edited")
            #expect(edited.link == "https://example.com/{argument}")
            #expect(edited.iconSymbol == "globe")
            #expect(edited.openWithBundleID == nil)
            #expect(edited.showsInRootSearch)
        }

        @Test func unpinningRemovesTheSavedPinStamp() {
            let editor = QuicklinkEditorSession(quicklink: Self.original)
            editor.isPinned = false
            #expect(editor.draft(now: Self.now).pinnedAt == nil)
        }

        @Test func aNewPinUsesTheSuppliedClock() {
            let editor = Self.githubEditor()
            editor.isPinned = true
            #expect(editor.draft(now: Self.now).pinnedAt == Self.now)
        }

        @Test func insertReplacesTheSelectionAndReturnsFocusToTheDestination() {
            let editor = QuicklinkEditorSession(quicklink: nil)
            editor.link = "https://example.com/query"
            let start = editor.link.index(editor.link.endIndex, offsetBy: -5)
            editor.selection = TextSelection(range: start..<editor.link.endIndex)
            editor.focusedField = .name
            editor.insert("{argument}")
            #expect(editor.link == "https://example.com/{argument}")
            #expect(editor.focusedField == .link)
        }

        @Test func insertWithoutASelectionAppends() {
            let editor = QuicklinkEditorSession(quicklink: nil)
            editor.link = "https://example.com/{argument}"
            editor.insert("{clipboard}")
            #expect(editor.link.hasSuffix("{argument}{clipboard}"))
        }

        @Test func successiveInsertionsKeepTheUnicodeCaret() {
            let editor = QuicklinkEditorSession(quicklink: nil)
            editor.link = "avant 👋 après"
            let cursor = editor.link.index(editor.link.startIndex, offsetBy: 7)
            editor.selection = TextSelection(range: cursor..<cursor)
            editor.insert("\n")
            #expect(editor.link == "avant 👋\n après")
            editor.insert("{date}")
            #expect(editor.link == "avant 👋\n{date} après")
        }

        @Test func tabVisitsEveryFieldInOrderAndShiftTabWraps() {
            let editor = QuicklinkEditorSession(quicklink: nil)
            var visited: [QuicklinkEditorSession.Field] = []
            for _ in QuicklinkEditorSession.Field.allCases {
                visited.append(editor.focusedField)
                editor.advanceFocus(backwards: false)
            }
            #expect(visited == QuicklinkEditorSession.Field.allCases)
            #expect(editor.focusedField == .link)
            editor.advanceFocus(backwards: true)
            #expect(editor.focusedField == .pin)
        }

        // MARK: - Store

        @Test func anAddedQuicklinkIsListedAndFoundByEntryID() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let github = try store.add(Self.link("GitHub", "https://github.com"))
            #expect(Self.names(store) == ["GitHub"])
            #expect(store.quicklink(entryID: github.entryID)?.id == github.id)
            #expect(github.isEnabled)
        }

        @Test func anEditIsStoredUnderTheSameIdentity() throws {
            let store = QuicklinkStore(directory: scratch.url)
            var github = try store.add(Self.link("GitHub", "https://github.com"))
            github.name = "GitHub Issues"
            github.link = "https://github.com/issues"
            try store.update(github)
            #expect(store.quicklink(id: github.id)?.name == "GitHub Issues")
            #expect(store.quicklink(id: github.id)?.link == "https://github.com/issues")
        }

        @Test func hidingFromRootSearchIsStored() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let github = try store.add(Self.link("GitHub", "https://github.com"))
            try store.setShowsInRootSearch(false, id: github.id)
            #expect(store.quicklink(id: github.id)?.showsInRootSearch == false)
        }

        @Test func disablingIsStoredAndKeepsEveryOtherField() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let github = try store.add(Self.link("GitHub", "https://github.com/issues"))
            try store.setEnabled(false, id: github.id)
            #expect(store.quicklink(id: github.id)?.isEnabled == false)
            #expect(store.quicklink(id: github.id)?.link == "https://github.com/issues")
        }

        @Test func aDuplicateIsANewIdentityWithADistinctNameAndTheSameDestinationAndFlag() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let github = try store.add(Self.link("GitHub Issues", "https://github.com/issues"))
            try store.setEnabled(false, id: github.id)
            let copy = try store.duplicate(id: github.id)
            #expect(copy.id != github.id)
            #expect(copy.name == "GitHub Issues Copy")
            #expect(copy.link == "https://github.com/issues")
            #expect(!copy.isEnabled)
        }

        @Test func removingDropsOnlyThatRow() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let github = try store.add(Self.link("GitHub", "https://github.com"))
            let copy = try store.duplicate(id: github.id)
            try store.remove(id: copy.id)
            #expect(store.quicklinks.map(\.id) == [github.id])
        }

        @Test(arguments: [
            (Quicklink(name: "", link: "https://x.com"), QuicklinkError.emptyName),
            (Quicklink(name: "Name", link: ""), .emptyLink),
            (Quicklink(name: "Name", link: "not a url"), .unresolvableLink),
            (Quicklink(name: "Na\0me", link: "https://x.com"), .invalidCharacter)
        ])
        func anInvalidQuicklinkIsRejected(_ draft: Quicklink, _ error: QuicklinkError) {
            let store = QuicklinkStore(directory: scratch.url)
            #expect(throws: error) { try store.add(draft) }
        }

        @Test func aTemplatedLinkIsAcceptedSinceItsDestinationIsKnownOnlyOnceExpanded() throws {
            let store = QuicklinkStore(directory: scratch.url)
            _ = try store.add(Self.link("Search", "https://x.com/?q={argument}"))
            #expect(store.quicklinks.count == 1)
        }

        @Test func aDuplicateNameIsRejectedIgnoringCase() throws {
            let store = QuicklinkStore(directory: scratch.url)
            _ = try store.add(Self.link("Search", "https://x.com/?q={argument}"))
            #expect(throws: QuicklinkError.duplicateName) {
                try store.add(Self.link("search", "https://other.com"))
            }
        }

        @Test func anEditDoesNotCollideWithItsOwnNameAndIsTrimmed() throws {
            let store = QuicklinkStore(directory: scratch.url)
            var renamed = try store.add(Self.link("Search", "https://x.com/?q={argument}"))
            renamed.name = "  Search  "
            #expect(throws: Never.self) { try store.update(renamed) }
            #expect(store.quicklinks[0].name == "Search")
        }

        // MARK: - Pinning

        @Test func unpinnedRowsSortByName() throws {
            let store = try pinningStore()
            #expect(Self.names(store) == ["Alpha", "Bravo", "Charlie"])
        }

        @Test func aPinLiftsTheRowAndASecondJoinsBelowTheFirst() throws {
            let store = try pinningStore()
            let charlie = store.quicklinks[2].id
            let alpha = store.quicklinks[0].id
            try store.togglePinned(id: charlie)
            #expect(Self.names(store) == ["Charlie", "Alpha", "Bravo"])
            try store.togglePinned(id: alpha)
            #expect(Self.names(store) == ["Charlie", "Alpha", "Bravo"])
        }

        @Test func editingAPinnedRowKeepsItsPlaceAndUnpinningDropsItBack() throws {
            let store = try pinningStore()
            let charlie = store.quicklinks[2].id
            try store.togglePinned(id: charlie)
            try store.togglePinned(id: store.quicklinks[1].id)
            var pinned = try #require(store.quicklink(id: charlie))
            pinned.name = "Charlie Renamed"
            try store.update(pinned)
            #expect(Self.names(store) == ["Charlie Renamed", "Alpha", "Bravo"])
            try store.togglePinned(id: charlie)
            #expect(Self.names(store) == ["Alpha", "Bravo", "Charlie Renamed"])
        }

        // MARK: - Persistence

        @Test func everyFieldSurvivesACloseAndReopen() throws {
            let id: UUID
            do {
                let store = QuicklinkStore(directory: scratch.url)
                var draft = Self.link("Downloads", "~/Downloads")
                draft.iconSymbol = "folder"
                draft.openWithBundleID = "com.apple.finder"
                id = try store.add(draft).id
                try store.togglePinned(id: id)
                try store.setEnabled(false, id: id)
            }
            let reopened = QuicklinkStore(directory: scratch.url)
            reopened.load()
            #expect(reopened.isAvailable)
            #expect(reopened.quicklinks.count == 1)
            let restored = try #require(reopened.quicklinks.first)
            #expect(restored.id == id)
            #expect(restored.name == "Downloads")
            #expect(restored.link == "~/Downloads")
            #expect(restored.iconSymbol == "folder")
            #expect(restored.openWithBundleID == "com.apple.finder")
            #expect(restored.isPinned)
            #expect(!restored.isEnabled)
        }

        /// The bound column order must match the read order, whatever order the table stores.
        @Test func aDatabaseWrittenElsewhereReadsColumnByColumn() throws {
            let id = UUID()
            try Self.execute(
                """
                CREATE TABLE quicklinks(
                  id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, link TEXT NOT NULL,
                  open_with TEXT, icon TEXT, in_root_search INTEGER NOT NULL DEFAULT 1,
                  pinned_at REAL, created_at REAL NOT NULL, is_enabled INTEGER NOT NULL DEFAULT 1
                );
                INSERT INTO quicklinks(id, name, link, open_with, icon, in_root_search, created_at)
                  VALUES('\(id.uuidString)', 'Jira', 'https://jira.example.com', NULL, 'ticket', 0, 1000);
                """, on: database)
            let store = QuicklinkStore(directory: scratch.url)
            store.load()
            let row = try #require(store.quicklinks.first)
            #expect(row.id == id)
            #expect(row.name == "Jira")
            #expect(row.link == "https://jira.example.com")
            #expect(row.iconSymbol == "ticket")
            #expect(row.openWithBundleID == nil)
            #expect(!row.showsInRootSearch)
            #expect(!row.isPinned)
            #expect(row.isEnabled)
        }

        /// Quicklinks are authored data, so an unreadable database is reported, never recreated.
        @Test func anUnreadableDatabaseIsReportedAndLeftExactlyAsItWas() throws {
            let garbage = Data("this is definitely not a database".utf8)
            try garbage.write(to: database)
            let store = QuicklinkStore(directory: scratch.url)
            #expect(!store.isAvailable)
            #expect(store.quicklinks.isEmpty)
            #expect(try Data(contentsOf: database) == garbage)
            #expect(throws: QuicklinkError.storageUnavailable) { try store.add(Self.link("Anything")) }
        }

        @Test func aFailedQueryKeepsTheLastLibraryUnavailableUntilItCanBeReadAgain() throws {
            let store = QuicklinkStore(directory: scratch.url)
            let link = try store.add(
                Quicklink(
                    name: "Kept", link: "https://example.com", createdAt: Date(timeIntervalSince1970: 1000)))
            try Self.execute("ALTER TABLE quicklinks RENAME TO offline", on: database)
            store.load()
            #expect(!store.isAvailable)
            #expect(store.quicklinks == [link])

            try Self.execute("UPDATE offline SET link = 'https://example.com/new'", on: database)
            try Self.execute("ALTER TABLE offline RENAME TO quicklinks", on: database)
            #expect(throws: QuicklinkError.storageUnavailable) { try store.remove(id: link.id) }
            #expect(throws: QuicklinkError.storageUnavailable) { try store.togglePinned(id: link.id) }
            #expect(throws: QuicklinkError.storageUnavailable) { try store.setEnabled(false, id: link.id) }
            #expect(throws: QuicklinkError.storageUnavailable) {
                try store.setShowsInRootSearch(false, id: link.id)
            }
            #expect(store.quicklinks == [link])

            store.load()
            #expect(store.isAvailable)
            var edited = link
            edited.link = "https://example.com/new"
            #expect(store.quicklinks == [edited])
        }

        @Test func aMalformedIDCannotProduceAnEmptyBackup() throws {
            let store = QuicklinkStore(directory: scratch.url)
            try store.add(Self.link("Kept"))
            try Self.execute("UPDATE quicklinks SET id = 'invalid'", on: database)

            let reopened = QuicklinkStore(directory: scratch.url)
            reopened.load()
            #expect(!reopened.isAvailable)
            var backup = SettingsBackup()
            #expect(throws: QuicklinkError.storageUnavailable) {
                try backup.gatherQuicklinks(from: reopened)
            }
            #expect(backup.quicklinks == nil)
        }

        @Test func anImportWhoseWriteFailsChangesNothingInMemoryOrOnDisk() throws {
            let store = QuicklinkStore(directory: scratch.url)
            _ = try store.add(Self.link("Kept"))
            var published = 0
            store.onChange = { _ in published += 1 }
            try Self.execute(
                """
                CREATE TRIGGER reject AFTER INSERT ON quicklinks WHEN NEW.name = 'Rejected'
                BEGIN SELECT RAISE(ABORT, 'rejected'); END;
                """, on: database)
            #expect(store.replace(with: [Self.link("Imported"), Self.link("Rejected")]) == 0)
            #expect(Self.names(store) == ["Kept"])
            #expect(published == 0)
            let reopened = QuicklinkStore(directory: scratch.url)
            reopened.load()
            #expect(Self.names(reopened) == ["Kept"])
        }

        @Test func aCleanImportAfterAFailedOneReplacesTheLibraryOnceSkippingADuplicateName() throws {
            let store = QuicklinkStore(directory: scratch.url)
            _ = try store.add(Self.link("Kept"))
            var published = 0
            store.onChange = { _ in published += 1 }
            try Self.execute(
                """
                CREATE TRIGGER reject AFTER INSERT ON quicklinks WHEN NEW.name = 'Rejected'
                BEGIN SELECT RAISE(ABORT, 'rejected'); END;
                """, on: database)
            #expect(store.replace(with: [Self.link("Imported"), Self.link("Rejected")]) == 0)
            #expect(store.replace(with: [Self.link("One"), Self.link("Two"), Self.link("one")]) == 2)
            #expect(Self.names(store) == ["One", "Two"])
            #expect(published == 1)
        }

        @Test func anAppendSkipsATakenNameKeepsTheLibraryAndPublishesOnce() {
            let store = QuicklinkStore(directory: scratch.url)
            _ = store.replace(with: [Self.link("One"), Self.link("Two")])
            var published = 0
            store.onChange = { _ in published += 1 }
            #expect(store.append([Self.link("Three"), Self.link("Two")]).map(\.name) == ["Three"])
            #expect(Self.names(store) == ["One", "Three", "Two"])
            #expect(published == 1)
        }

        // MARK: - Archive

        @Test func everyFieldSurvivesAnExportAndImport() throws {
            // Whole seconds: the archive is ISO 8601 so a reader can hand-edit it.
            let stamp = Date(timeIntervalSince1970: 500)
            let pinned = Quicklink(
                name: "Pinned", link: "~/Downloads", openWithBundleID: "com.apple.finder",
                iconSymbol: "folder",
                isEnabled: false, showsInRootSearch: false, pinnedAt: stamp, createdAt: stamp)
            let source = [Quicklink(name: "GitHub", link: "https://github.com", createdAt: stamp), pinned]
            #expect(try QuicklinkArchive.decode(QuicklinkArchive.encode(source)) == source)
        }

        @Test func aMergeImportsOnlyTheNewQuicklinkUnderAFreshIdentityAndCountsTheRest() throws {
            let existing = [Self.link("GitHub", "https://github.com"), Self.link("Downloads", "~/Downloads")]
            let incoming = [
                Self.link("github", "https://elsewhere.com"),
                Self.link("Repos", "https://github.com"),
                Self.link("Jira", "https://jira.example.com"),
                Self.link("Jira Two", "https://jira.example.com")
            ]
            let result = QuicklinkArchive.merge(incoming, into: existing)
            #expect(result.additions.count == 1)
            #expect(result.skipped == 3)
            let added = try #require(result.additions.first)
            #expect(added.name == "Jira")
            #expect(added.id != incoming[2].id)
        }

        @Test func importingTheSameFileTwiceAddsNothing() {
            let existing = [Self.link("GitHub", "https://github.com"), Self.link("Downloads", "~/Downloads")]
            let result = QuicklinkArchive.merge(existing, into: existing)
            #expect(result.additions.isEmpty)
            #expect(result.skipped == 2)
        }

        @Test func aHandWrittenArchiveDecodesWithItsDefaults() throws {
            let handWritten = Data(
                #"{ "version": 1, "quicklinks": [ { "name": "Staging", "link": "https://staging.example.com" } ] }"#
                    .utf8)
            let first = try #require(try QuicklinkArchive.decode(handWritten).first)
            #expect(first.name == "Staging")
            #expect(first.isEnabled)
            #expect(first.showsInRootSearch)
            #expect(first.pinnedAt == nil)
        }

        @Test func aBareArrayAlsoDecodes() throws {
            let bareArray = Data(#"[{ "name": "A", "link": "https://a.example.com" }]"#.utf8)
            #expect(try QuicklinkArchive.decode(bareArray).count == 1)
        }

        @Test(arguments: [
            ("{}", QuicklinkArchive.ArchiveError.unreadable),
            (#"{"version":1,"quicklinks":[]}"#, .empty)
        ])
        func anUnrelatedOrEmptyArchiveIsRejected(_ json: String, _ error: QuicklinkArchive.ArchiveError) {
            #expect(throws: error) { try QuicklinkArchive.decode(Data(json.utf8)) }
        }

        // MARK: - Raycast import

        @Test func anEmptyOrUnrecognizedContainerImportsNothing() {
            #expect(RaycastQuicklinkImport.parse(["quicklinks": []]).isEmpty)
            #expect(RaycastQuicklinkImport.parse(["foo": 1]).isEmpty)
        }

        @Test func validEntriesImportInSourceOrder() {
            #expect(Self.raycastExport().map(\.name) == ["Search", "Dash", "Via platform", "Anna", "Named"])
        }

        @Test func aQueryTokenInEitherCaseIsRewrittenAndARealArgumentLeftAlone() throws {
            let imported = Self.raycastExport()
            try #require(imported.count == 5)
            #expect(imported[0].link == "https://google.com/search?q={argument}")
            #expect(imported[3].link == "https://annas-archive.org/search?q={argument}")
            #expect(imported[4].link == #"https://x.com?q={argument name="Keyword"}"#)
        }

        @Test func anAppPathAndAPlatformIDResolveThroughTheSameLookup() throws {
            let imported = Self.raycastExport()
            try #require(imported.count == 5)
            #expect(imported[1].openWithBundleID == "com.google.Chrome")
            #expect(imported[2].openWithBundleID == "com.google.Chrome")
        }

        @Test func theExportsCreationDateIsKept() throws {
            let first = try #require(Self.raycastExport().first)
            #expect(first.createdAt == Date(timeIntervalSince1970: 1_780_497_120))
        }

        @Test func aBareArrayStillParses() {
            let bare = RaycastQuicklinkImport.parse([["name": "Bare", "link": "https://bare.example"]])
            #expect(bare.map(\.name) == ["Bare"])
        }

        @Test func aParameterNamedQueryIsNotRewrittenAsTheToken() {
            let link = #"https://x.com?q={argument name="query"}"#
            #expect(RaycastQuicklinkImport.rewrittenLink(link) == link)
        }

        // MARK: - Helpers

        private static let original = Quicklink(
            name: "Original", link: "https://example.com", openWithBundleID: "test.browser",
            iconSymbol: "star",
            isEnabled: false, showsInRootSearch: false, pinnedAt: now, createdAt: now.addingTimeInterval(-60))

        private var database: URL { scratch.url.appending(path: "quicklinks.sqlite3") }

        private func pinningStore() throws -> QuicklinkStore {
            let store = QuicklinkStore(directory: scratch.url)
            for name in ["Alpha", "Bravo", "Charlie"] { _ = try store.add(Self.link(name)) }
            return store
        }

        private static func githubEditor() -> QuicklinkEditorSession {
            let editor = QuicklinkEditorSession(quicklink: nil)
            editor.name = " GitHub "
            editor.link = " https://github.com "
            return editor
        }

        private static func link(_ name: String, _ target: String = "https://example.com") -> Quicklink {
            Quicklink(name: name, link: target)
        }

        private static func names(_ store: QuicklinkStore) -> [String] {
            store.quicklinks.map(\.name)
        }

        private static func raycastExport() -> [Quicklink] {
            let bundleIDs = ["/Applications/Chrome.app": "com.google.Chrome"]
            return RaycastQuicklinkImport.parse(
                [
                    "schemaVersion": 1,
                    "openWithPlatforms": [["id": "plat-1", "macos": "/Applications/Chrome.app"]],
                    "quicklinks": [
                        [
                            "name": " Search ", "link": " https://google.com/search?q={Query} ",
                            "createdAt": "2026-06-03T14:32:00Z"
                        ],
                        [
                            "name": "Dash", "link": "https://kapeli.com",
                            "openWith": "/Applications/Chrome.app"
                        ],
                        ["name": "Via platform", "link": "https://via.example", "openWith": "plat-1"],
                        ["name": "Anna", "link": "https://annas-archive.org/search?q={query}"],
                        ["name": "Named", "link": #"https://x.com?q={argument name="Keyword"}"#],
                        ["name": "  ", "link": "https://skip.example"],
                        ["name": "No link"],
                        ["name": "Missing Text"]
                    ]
                ],
                bundleIDForAppPath: { bundleIDs[$0] })
        }

        /// Writes a database the store didn't create, which is the only way to prove it reads one.
        private static func execute(_ sql: String, on database: URL) throws {
            var handle: OpaquePointer?
            defer { sqlite3_close(handle) }
            try #require(sqlite3_open(database.path, &handle) == SQLITE_OK)
            try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
        }
    }
}
