import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite.WindowRoomTests {
    // MARK: The record

    @Test func aMinimalRoomDecodesWithAutoAndWindowDefaults() throws {
        let json = #"{"name":"Research","windows":[{"bundleID":"com.example.notes"}]}"#
        let room = try JSONDecoder().decode(Room.self, from: Data(json.utf8))
        #expect(room.layout == .auto)
        #expect(room.layoutsByDisplay.isEmpty)
        #expect(room.windows[0].appName == "com.example.notes")
        #expect(room.windows[0].title.isEmpty)
    }

    static let design: Room = {
        var room = Room(name: "Design", windows: [window("figma", title: "Flows", id: 12)], layout: .grid)
        room.layoutsByDisplay["abc"] = .stack
        room.windows[0].cell = Cell(column: 0, columns: 12, row: 0, rows: 12)
        return room
    }()

    @Test func aRoomRoundTripsThroughJSON() throws {
        let room = Self.design
        #expect(try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room)) == room)
    }

    @Test func aDisplaysLayoutMatchesOnAnyCaseAndNoDisplayTakesTheRooms() {
        #expect(Self.design.layout(onDisplay: "ABC") == .stack)
        #expect(Self.design.layout(onDisplay: nil) == .grid)
    }

    @Test func aRoomsEntryIDRoundTripsAndAnotherKindsIsNoRoom() {
        let room = Self.design
        #expect(Room.id(fromEntryID: room.entryID) == room.id)
        #expect(Room.id(fromEntryID: "window-layout:\(room.id.uuidString)") == nil)
    }

    static let older = Room(name: "B", lastEnteredAt: Date(timeIntervalSince1970: 10))
    static let newer = Room(name: "A", lastEnteredAt: Date(timeIntervalSince1970: 20))
    static let never = Room(name: "0")

    @Test func roomsSortMostRecentlyEnteredFirst() {
        #expect(
            [Self.older, Self.never, Self.newer].sorted(by: Room.enteredMoreRecently).map(\.name) == [
                "A", "B", "0"
            ])
    }

    @Test func goingBackSkipsTheCurrentRoomAndWithNoneEntersTheLastOne() {
        let rooms = [Self.older, Self.never, Self.newer]
        #expect(Room.previous(to: Self.newer.id, in: rooms)?.name == "B")
        #expect(Room.previous(to: nil, in: rooms)?.name == "A")
    }

    @Test func aRoomNeverEnteredIsNowhereToGoBackTo() {
        #expect(Room.previous(to: Self.newer.id, in: [Self.never, Self.newer]) == nil)
    }

    @Test func anEditedRoomKeepsItsRuntimeOnlyWhereTheAppMatches() {
        let learned = Room(
            name: "Design", windows: [Self.window("figma", id: 12), Self.window("notes", id: 13)],
            lastEnteredAt: Date(timeIntervalSince1970: 30))
        let edited = Room(
            id: learned.id, name: "Design Review", windows: [Self.window("figma"), Self.window("mail")]
        )
        .keepingRuntime(of: learned)
        #expect(edited.name == "Design Review")
        #expect(edited.lastEnteredAt == learned.lastEnteredAt)
        #expect(edited.windows.map(\.windowID) == [12, nil], "a number returns only to the same app")
    }

    // MARK: The room library

    @MainActor @Test func aNewRoomStoreIsEmpty() throws {
        let scratch = try ScratchDefaults("window-rooms")
        #expect(RoomStore(defaults: scratch.defaults).rooms.isEmpty)
    }

    @MainActor
    @Test(arguments: [
        (Room(name: "Empty"), RoomValidationError.noWindows),
        (Room(name: "  ", windows: [window("a")]), .emptyName)
    ])
    func aRoomNeedsANameAndAWindow(_ room: Room, _ error: RoomValidationError) throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        #expect(throws: error) { try store.add(room) }
    }

    @MainActor @Test func namesTrimAndEmptyWindowsDrop() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let design = try RoomStore(defaults: scratch.defaults).add(
            Room(name: " Design ", windows: [Self.window("figma", id: 1), Self.window(" ")]))
        #expect(design.name == "Design")
        #expect(design.windows.count == 1)
    }

    @MainActor @Test func roomNamesAreUniqueRegardlessOfCase() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        try store.add(Room(name: "Design", windows: [Self.window("figma", id: 1)]))
        #expect(throws: RoomValidationError.duplicateName) {
            try store.add(Room(name: "design", windows: [Self.window("a")]))
        }
    }

    @MainActor @Test func roomsKeepNameOrderAndEachCommitReportsOnce() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        var changes = 0
        store.onChange = { _ in changes += 1 }
        try store.add(Room(name: "Design", windows: [Self.window("figma", id: 1)]))
        #expect(throws: RoomValidationError.duplicateName) {
            try store.add(Room(name: "design", windows: [Self.window("a")]))
        }
        try store.add(Room(name: "Build", windows: [Self.window("editor", id: 2)]))
        #expect(store.rooms.map(\.name) == ["Build", "Design"])
        #expect(changes == 2, "a refused add reports nothing")
    }

    @MainActor @Test func aRoomIsFoundByNameAndClaimsOnlyOtherRoomsWindows() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        try store.add(Room(name: "Design", windows: [Self.window("figma", id: 1)]))
        let build = try store.add(Room(name: "Build", windows: [Self.window("editor", id: 2)]))
        #expect(store.room(named: " BUILD ")?.id == build.id)
        #expect(store.claimedWindowIDs(excluding: build.id) == [1])
    }

    @MainActor @Test func aDisplayLayoutAndTheLastEntryPersist() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        let build = try store.add(Room(name: "Build", windows: [Self.window("editor", id: 2)]))
        store.setLayout(.columns, for: build.id, onDisplay: "DISPLAY")
        store.markEntered(id: build.id, at: Date(timeIntervalSince1970: 100))
        let reloaded = try #require(RoomStore(defaults: scratch.defaults).room(id: build.id))
        #expect(reloaded.layout(onDisplay: "display") == .columns)
        #expect(reloaded.lastEnteredAt == Date(timeIntervalSince1970: 100))
    }

    @MainActor @Test func oneBadRecordNeverCostsTheLibrary() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let mixed = #"[{"name":"Kept","layout":"someday","windows":[{"bundleID":"a"}]},{"windows":[]}]"#
        scratch.defaults.set(Data(mixed.utf8), forKey: "windowRooms")
        let rooms = RoomStore(defaults: scratch.defaults).rooms
        #expect(rooms.map(\.name) == ["Kept"])
        #expect(rooms.first?.layout == .auto, "an unknown layout resets to Auto")
    }

    @MainActor @Test func aRoomRemovesAndAnImportDropsDuplicatesAndEmptyRooms() throws {
        let scratch = try ScratchDefaults("window-rooms")
        let store = RoomStore(defaults: scratch.defaults)
        try store.add(Room(name: "Design", windows: [Self.window("figma", id: 1)]))
        let build = try store.add(Room(name: "Build", windows: [Self.window("editor", id: 2)]))
        #expect(store.remove(id: build.id)?.name == "Build")
        #expect(store.rooms.count == 1)
        let imported = store.replace(with: [
            Room(name: "One", windows: [Self.window("a")]), Room(name: "one", windows: [Self.window("b")]),
            Room(name: "Two", windows: [])
        ])
        #expect(imported == 1)
        #expect(store.rooms.map(\.name) == ["One"])
    }

    // MARK: Minimum sizes

    @MainActor @Test func anUnknownAppHasNoMinimum() throws {
        let scratch = try ScratchDefaults("window-room-minimums")
        #expect(RoomMinimumSizeStore(defaults: scratch.defaults).size(for: "app") == .zero)
    }

    @MainActor @Test func eachAxisIsLearnedOnItsOwnAndOnlyWhenItGrowsAndPersists() throws {
        let scratch = try ScratchDefaults("window-room-minimums")
        let store = RoomMinimumSizeStore(defaults: scratch.defaults)
        #expect(store.learn(CGSize(width: 900, height: 0), for: "app"), "a refused width is learned")
        #expect(!store.learn(CGSize(width: 800, height: 0), for: "app"), "a smaller size teaches nothing")
        #expect(store.learn(CGSize(width: 0, height: 600), for: "app"))
        #expect(!store.learn(CGSize(width: CGFloat.infinity, height: 0), for: "app"), "a non-finite size")
        #expect(
            RoomMinimumSizeStore(defaults: scratch.defaults).size(for: "app")
                == CGSize(width: 900, height: 600))
    }

    // MARK: The parking ledger

    static let parked = RoomParkingLedger.Entry(
        windowID: 5, bundleID: "chrome", title: "X", frame: CGRect(x: 1, y: 2, width: 3, height: 4))

    @MainActor @Test func theLedgerKeepsTheFirstWayBackAndPersistsIt() throws {
        let scratch = try ScratchDirectory("window-room-ledger")
        let url = scratch.url.appending(path: "room-parking.json")
        let ledger = RoomParkingLedger(fileURL: url)
        #expect(ledger.isEmpty)
        #expect(ledger.record(Self.parked), "an entry is written before its window moves")
        var parkedAgain = Self.parked
        parkedAgain.frame = CGRect(x: 5000, y: 5000, width: 3, height: 4)
        #expect(ledger.record(parkedAgain), "a second record writes too")
        #expect(ledger.entry(for: 5) == Self.parked)
        #expect(RoomParkingLedger(fileURL: url).entries == ledger.entries)
    }

    @MainActor @Test func aQuitAppsEntriesAndAWindowBackHomeAreForgotten() throws {
        let scratch = try ScratchDirectory("window-room-ledger")
        let url = scratch.url.appending(path: "room-parking.json")
        let ledger = RoomParkingLedger(fileURL: url)
        #expect(ledger.record(Self.parked))
        ledger.keepOnly(bundleIDs: ["mail"])
        #expect(ledger.isEmpty)
        #expect(RoomParkingLedger(fileURL: url).isEmpty)
        #expect(ledger.record(Self.parked))
        ledger.forget([5])
        #expect(RoomParkingLedger(fileURL: url).isEmpty)
    }

    @MainActor @Test func aLedgerThatCannotBeWrittenRefusesTheMove() throws {
        let scratch = try ScratchDirectory("window-room-ledger")
        let ledger = RoomParkingLedger(fileURL: scratch.url.appending(path: "missing/room-parking.json"))
        #expect(!ledger.record(Self.parked))
    }

    @MainActor @Test func anUnreadableLedgerStartsOverAndIsKeptAside() throws {
        let scratch = try ScratchDirectory("window-room-ledger")
        let url = scratch.url.appending(path: "room-parking.json")
        try Data("{ not json".utf8).write(to: url)
        #expect(RoomParkingLedger(fileURL: url).isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(
            atPath: scratch.url.path(percentEncoded: false))
        #expect(kept.filter { $0.hasPrefix("room-parking.unreadable-") }.count == 1)
    }
}
