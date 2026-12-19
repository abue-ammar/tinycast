import CalculatorEngine
import Foundation
import Testing

@testable import FileIndexing
@testable import Tinycast

extension PaletteSuite {
    @MainActor
    @Suite("Selection")
    struct PaletteSelectionTests {
        @Test(arguments: [
            (0, 0, 0), (0, 7, 0), (1, 3, 0), (3, Int.min, 0), (3, -1, 0),
            (3, 1, 1), (3, 2, 2), (3, 3, 2), (3, Int.max, 2)
        ])
        func selectionStaysWithinTheVisibleRows(_ count: Int, _ selection: Int, _ expected: Int) {
            let state = PaletteState()
            state.selection = selection
            #expect(state.clampedSelection(rowCount: count) == expected)
            #expect(state.selection == selection)
        }

        @Test func anEmptyLauncherHasNoSelectableRows() {
            let list = LauncherScreen.makeRows(
                hasWidgets: false, card: nil, favorites: [], results: [], files: [], fallbacks: [])
            #expect(list.rows.isEmpty)
            #expect(list.entryStart == 0)
        }

        @Test func aCalculatorCardCanBeTheOnlyRow() throws {
            let answer = try #require(
                CalcEngine.evaluate(
                    "1+2", now: Date(timeIntervalSince1970: 0), calendar: Calendar(identifier: .gregorian)))
            let list = LauncherScreen.makeRows(
                hasWidgets: false, card: .calc(answer), favorites: [], results: [], files: [], fallbacks: [])
            #expect(list.rows == [.calc(answer)])
            #expect(list.entryStart == 1)
        }

        @Test func aColorCardPrecedesAllResultKindsWithoutSelectableHeaders() {
            let color = ColorValue(red: 1, green: 0, blue: 0)
            let app = entry("Paint", kind: .application)
            let link = entry("Colors", kind: .quicklink)
            let list = LauncherScreen.makeRows(
                hasWidgets: false, card: .color(color), favorites: [], results: [app, link],
                files: [], fallbacks: [])
            #expect(list.rows == [.color(color), .entry(app), .entry(link)])
            #expect(list.entryStart == 1)
        }

        @Test(arguments: [(false, false, 0), (false, true, 1), (true, false, 1), (true, true, 2)])
        func favoritesFollowTheWidgetRowAndMeetingCard(
            _ widgets: Bool, _ hasMeeting: Bool, _ firstFavorite: Int
        ) {
            let now = Date(timeIntervalSince1970: 0)
            let meeting = MeetingEvent(
                id: "meeting", title: "Review", start: now, end: now.addingTimeInterval(60),
                isAllDay: false, isDeclined: false, calendarID: "work", calendarName: "Work",
                calendarColor: nil, calendarItemID: "event", link: nil)
            let file = FileSearchResult(
                url: home.appending(path: "Notes"), isDirectory: true, homeDirectory: home)
            let app = entry("Mail", kind: .application)
            let result = entry("Settings", kind: .systemSettings)
            let list = LauncherScreen.makeRows(
                hasWidgets: widgets, card: hasMeeting ? .meeting(meeting, now: now) : nil,
                favorites: [.file(file), .entry(app)], results: [result], files: [], fallbacks: [])

            #expect(list.entryStart == firstFavorite)
            #expect(list.rows.firstIndex(of: .widgets) == (widgets ? 0 : nil))
            #expect(list.rows.firstIndex(of: .meeting(meeting)) == (hasMeeting ? firstFavorite - 1 : nil))
            #expect(Array(list.rows.dropFirst(firstFavorite)) == [.file(file), .entry(app), .entry(result)])
        }

        @Test func returningToSearchFollowsTheCommandWhenItsVisitChangesTheOrder() throws {
            let calculator = LauncherScreen.Row.entry(CommandCatalog.makeEntry(.calculatorHistory))
            let clipboard = LauncherScreen.Row.entry(CommandCatalog.makeEntry(.clipboardHistory))
            let state = PaletteState()
            state.query = "hist"
            state.selection = 1
            state.launchingEntryID = clipboard.id
            state.push(mode: .clipboard)
            state.launchingEntryID = nil

            try #require(state.pop())
            #expect(state.restoredLauncherSelection(in: [clipboard, calculator]) == 0)
            #expect(state.restoredLauncherSelection(in: [.widgets, calculator, clipboard]) == 2)
            #expect(state.restoredLauncherSelection(in: [calculator]) == nil)
            state.query = "history"
            #expect(state.restoredLauncherSelection(in: [clipboard, calculator]) == nil)
        }

        @Test func returningFromAPinnedCommandAccountsForTheWidgetRow() {
            let id = ExtensionCommandID(extensionID: "hello", command: "greet").entryID
            let command = entry(id, kind: .extensionCommand)
            let list = LauncherScreen.makeRows(
                hasWidgets: true, card: nil, favorites: [.entry(command)], results: [], files: [],
                fallbacks: [])
            let state = PaletteState()
            state.prepare(mode: .launcher)
            state.noteVisible(true)
            state.selection = list.entryStart
            state.push(mode: .extensionCommand)
            state.query = "private"
            #expect(state.pop())

            #expect(state.mode == .launcher)
            #expect(state.query.isEmpty)
            #expect(state.clampedSelection(rowCount: list.rows.count) == 1)
            #expect(list.rows == [.widgets, .entry(command)])
            #expect(state.clampedSelection(rowCount: 1) == 0)
        }

        @Test func fileAndFallbackHitsStayDistinctFromTheirMatchingEntries() {
            let app = entry("Paint.app", kind: .application)
            let file = FileSearchResult(url: app.url, isDirectory: true, homeDirectory: home)
            let fallback = Fallback.builtin(.searchFiles)
            let command = entry(fallback.id, kind: .command)
            let list = LauncherScreen.makeRows(
                hasWidgets: false, card: nil, favorites: [], results: [app, command],
                files: [file], fallbacks: [(fallback, command)])
            #expect(list.rows == [.entry(app), .entry(command), .file(file), .fallback(fallback, command)])
            #expect(Set(list.rows.map(\.id)).count == 4)
        }

        private let home = URL(filePath: "/Users/tester", directoryHint: .isDirectory)

        private func entry(_ name: String, kind: AppEntry.Kind) -> AppEntry {
            let url = home.appending(path: name)
            return AppEntry(
                id: kind == .application ? url.path : name, name: name, url: url, bundleID: nil, kind: kind)
        }
    }
}
