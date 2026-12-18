import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Settings File")
    struct WindowFileTests {
        // MARK: Command shortcuts

        @Test func everyCommandIsListedInCatalogOrderWithItsChordOrNull() {
            let json = WindowManagementFileFormat.json(commandShortcuts: [.leftHalf: "ctrl+option+left"])
            let members = json.members ?? []
            #expect(members.count == WindowCommand.ID.allCases.count)
            #expect(members.first?.key == WindowCommand.ID.allCases.first?.rawValue)
            #expect(json["left-half"] == "ctrl+option+left")
            #expect(json["right-half"] == .null)
        }

        @Test func theShortcutListReadsBackWithNothingToReport() throws {
            let json = WindowManagementFileFormat.json(commandShortcuts: [.leftHalf: "ctrl+option+left"])
            let decoded = try #require(WindowManagementFileFormat.commandShortcuts(from: json))
            #expect(decoded.texts[.leftHalf] == "ctrl+option+left")
            #expect(decoded.texts[.rightHalf] == .some(nil))
            #expect(decoded.problems == [])
        }

        @Test func aHandEditedShortcutListKeepsWhatItCannotReadAndReportsIt() throws {
            let edited = try #require(
                WindowManagementFileFormat.commandShortcuts(
                    from: .object(["left-half": 1, "no-such-command": "cmd+k"])))
            #expect(
                !edited.texts.keys.contains(.leftHalf),
                "a number is not a chord, so the command keeps its own")
            #expect(edited.texts[.rightHalf] == .some(nil), "one left out is unbound")
            #expect(edited.problems.count == 2)
        }

        @Test func aShortcutListMustBeAnObject() {
            #expect(WindowManagementFileFormat.commandShortcuts(from: .array([])) == nil)
        }

        // MARK: Command aliases

        @Test func onlyACommandWithAnAliasIsListedAndItReadsBack() throws {
            let json = WindowManagementFileFormat.json(commandAliases: [.leftHalf: "lh"])
            #expect(json.members?.map(\.key) == ["left-half"])
            let decoded = try #require(WindowManagementFileFormat.commandAliases(from: json))
            #expect(decoded.texts[.leftHalf] == "lh")
        }

        @Test func aFlagIsNotAnAliasSoTheCommandKeepsItsOwnAndItIsReported() throws {
            let edited = try #require(
                WindowManagementFileFormat.commandAliases(from: .object(["left-half": true])))
            #expect(!edited.texts.keys.contains(.leftHalf))
            #expect(edited.problems.count == 1)
        }

        // MARK: Custom sizes

        static let reading = CustomWindowSize(
            name: "Reading", width: .init(60, .percent), height: .init(900, .points), anchor: .bottomLeft,
            offset: .init(x: 10, y: -20))

        static let handWrittenSizes: SettingsFileJSON = .array([
            .object(["name": "Tall", "width": "50 %", "height": 800]),
            .object(["name": "Wide", "width": "wide", "height": "50%"]),
            .object(["name": "Odd", "width": "40%", "height": "40%", "position": "middle"])
        ])

        @Test func aCustomSizeSpellsItsUnitsAndALowerCaseID() {
            let json = WindowManagementFileFormat.json(Self.reading, shortcut: "hyper+r", alias: "rd")
            #expect(json["width"] == "60%")
            #expect(json["height"] == "900pt")
            #expect(json["id"] == .string(Self.reading.id.uuidString.lowercased()))
        }

        @Test func aCustomSizeRoundTripsWithItsShortcutAndAlias() throws {
            let json = WindowManagementFileFormat.json(Self.reading, shortcut: "hyper+r", alias: "rd")
            let decoded = try #require(WindowManagementFileFormat.customSizes(from: .array([json])))
            #expect(decoded.records == [Self.reading])
            #expect(decoded.shortcuts == [Self.reading.id: "hyper+r"])
            #expect(decoded.aliases == [Self.reading.id: "rd"])
        }

        @Test func aCustomSizeKeepsFractionalPercentagesOnBothAxes() throws {
            let json: SettingsFileJSON = .array([
                .object(["name": "Third", "width": "33.3333%", "height": "66.6667%"])
            ])
            let decoded = try #require(WindowManagementFileFormat.customSizes(from: json))
            let size = try #require(decoded.records.first)
            let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
            #expect(size.frame(in: visible, gap: 0) == CGRect(x: 480, y: 150, width: 480, height: 600))
            let written = WindowManagementFileFormat.json(size, shortcut: nil, alias: nil)
            #expect(written["width"] == "33.3333%")
            #expect(written["height"] == "66.6667%")
        }

        @Test func aSizeWrittenWithoutAnIDGetsTheSameOneOnEveryRead() throws {
            let first = try #require(WindowManagementFileFormat.customSizes(from: Self.handWrittenSizes))
            let second = try #require(WindowManagementFileFormat.customSizes(from: Self.handWrittenSizes))
            #expect(first.records.first?.id == second.records.first?.id)
        }

        @Test func handWrittenSizesReadLeniently() throws {
            let decoded = try #require(WindowManagementFileFormat.customSizes(from: Self.handWrittenSizes))
            let tall = try #require(decoded.records.first)
            #expect(tall.width == .init(50, .percent), "a spaced percent is a percent")
            #expect(tall.height == .init(800, .points), "a bare number is points")
            #expect(
                decoded.records.map(\.name) == ["Tall", "Odd"], "a size without a readable width is skipped")
            #expect(decoded.shortcuts.isEmpty, "a shortcut left out keeps its value")
            #expect(decoded.aliases.isEmpty, "an alias left out keeps its value")
            #expect(decoded.records.last?.anchor == .center, "an unknown position falls back to the centre")
            #expect(decoded.problems.count == 2)
        }

        // MARK: Layouts

        static let display = WindowLayoutDisplay(uuid: "37D8832A-0000", name: "Built-in")
        static let editor = WindowLayoutEntry(
            bundleID: "com.example.editor", argument: "~/Code", display: display, widthFraction: 2.0 / 3,
            heightFraction: 1, anchor: .left, offset: CGPoint(x: 4, y: -2))
        static let browser = WindowLayoutEntry(
            bundleID: "com.example.browser", display: display, widthFraction: 1.0 / 3, anchor: .right)
        static let coding = WindowLayout(
            name: "Coding", iconSymbol: "star", usesPreferredGap: false, entries: [editor, browser],
            frontmostEntryID: browser.id)
        static let codingJSON = WindowManagementFileFormat.json(coding, shortcut: nil, alias: nil)

        @Test func anAppsDisplayCarriesItsID() {
            #expect(Self.codingJSON["apps"]?.items?.first?["display"]?["id"] == "37D8832A-0000")
        }

        @Test func aLayoutRoundTripsExactly() throws {
            let decoded = try #require(WindowManagementFileFormat.layouts(from: .array([Self.codingJSON])))
            let read = try #require(decoded.records.first)
            #expect(read.id == Self.coding.id)
            #expect(read.name == "Coding")
            #expect(read.iconSymbol == "star")
            #expect(read.usesPreferredGap == false)
            #expect(read.entries.map(\.bundleID) == ["com.example.editor", "com.example.browser"])
            #expect(read.entries.first?.widthFraction == 2.0 / 3)
            #expect(read.entries.first?.argument == "~/Code")
            #expect(read.entries.first?.offset == CGPoint(x: 4, y: -2))
            #expect(read.entries.last?.anchor == .right)
            #expect(read.frontmostEntryID == read.entries.last?.id, "the frontmost app is the one marked")
        }

        @Test func readingTheSameLayoutTextTwiceYieldsTheSameLayout() throws {
            let first = try #require(WindowManagementFileFormat.layouts(from: .array([Self.codingJSON])))
            let second = try #require(WindowManagementFileFormat.layouts(from: .array([Self.codingJSON])))
            #expect(first.records == second.records)
        }

        @Test func nullClearsALayoutsShortcutAndAlias() throws {
            let decoded = try #require(WindowManagementFileFormat.layouts(from: .array([Self.codingJSON])))
            #expect(decoded.shortcuts == [Self.coding.id: nil])
            #expect(decoded.aliases == [Self.coding.id: nil])
        }

        @Test func anAppWithoutADisplayIsSkippedAndReported() throws {
            let broken = try #require(
                WindowManagementFileFormat.layouts(
                    from: .array([
                        .object(["name": "Half", "apps": .array([.object(["app": "com.example.a"])])])
                    ])
                ))
            #expect(broken.records.first?.entries.isEmpty == true)
            #expect(broken.problems.count == 1)
        }

        // MARK: Rooms

        static let writing = Room(
            name: "Writing",
            windows: [
                RoomWindow(
                    bundleID: "com.example.notes", appName: "Notes", title: "Draft", windowID: 42,
                    unitFrame: CGRect(x: 0, y: 0, width: 0.6, height: 1),
                    cell: RoomGrid.Cell(column: 0, columns: 8, row: 0, rows: 12))
            ], layout: .focus, layoutsByDisplay: ["abc": .columns],
            lastEnteredAt: Date(timeIntervalSince1970: 100))
        static let writingJSON = WindowManagementFileFormat.json(
            writing, shortcut: "ctrl+option+w", alias: "wr")

        @Test func aRoomsRuntimeStateNeverReachesTheFile() {
            let windowKeys = Self.writingJSON["windows"]?.items?.first?.members?.map(\.key) ?? []
            #expect(!windowKeys.contains("windowID"))
            #expect(Self.writingJSON["lastEnteredAt"] == nil)
        }

        @Test func aRoomRoundTripsItsConfigurationShortcutAndAlias() throws {
            let decoded = try #require(WindowManagementFileFormat.rooms(from: .array([Self.writingJSON])))
            var expected = Self.writing
            expected.lastEnteredAt = nil
            expected.windows[0].windowID = nil
            #expect(decoded.records == [expected])
            #expect(decoded.shortcuts == [Self.writing.id: "ctrl+option+w"])
            #expect(decoded.aliases == [Self.writing.id: "wr"])
        }

        @Test func aHandEditedRoomListResetsAnUnknownLayoutAndSkipsANamelessRoom() throws {
            let edited = try #require(
                WindowManagementFileFormat.rooms(
                    from: .array([
                        .object([
                            "name": "Later", "layout": "someday", "windows": .array([.object(["app": "a"])])
                        ]
                        ),
                        .object(["windows": .array([])])
                    ])))
            #expect(edited.records.first?.layout == .auto)
            #expect(edited.records.count == 1)
            #expect(edited.problems.count == 2)
        }

        @Test func anAliasThatIsNotTextIsReported() throws {
            let typed = try #require(
                WindowManagementFileFormat.rooms(from: .array([.object(["name": "Typed", "alias": 3])])))
            #expect(typed.aliases.isEmpty)
            #expect(typed.problems.count == 1)
        }
    }
}
