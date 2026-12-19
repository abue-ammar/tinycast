import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite.WindowRoomTests {
    static func screen(_ visible: CGRect, uuid: String = "display-a", id: Int = 1) -> WindowLayoutScreen {
        WindowLayoutScreen(
            display: WindowLayoutDisplay(uuid: uuid, name: uuid),
            screen: WindowPlacementEngine.Screen(id: id, frame: visible, visibleFrame: visible))
    }

    static func live(
        _ handle: Int, _ bundleID: String, title: String = "", id: UInt32? = nil,
        frame: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600), minimized: Bool = false
    ) -> RoomLiveWindow {
        RoomLiveWindow(
            handle: handle, bundleID: bundleID, appName: bundleID, title: title, windowID: id, frame: frame,
            isMinimized: minimized)
    }

    static func window(_ bundleID: String, title: String = "", id: UInt32? = nil) -> RoomWindow {
        RoomWindow(bundleID: bundleID, appName: bundleID, title: title, windowID: id)
    }

    // MARK: Learning a room

    static let columnsOnMonitor = RoomLayoutEngine.frames(count: 2, kind: .columns, in: monitor, gap: gap)
    static let sideBySide = [
        live(0, "app.a", title: "A", id: 1, frame: columnsOnMonitor[1]),
        live(1, "app.b", title: "B", id: 2, frame: columnsOnMonitor[0])
    ]
    static let build = Room(name: "Build", windows: [window("app.gone", title: "Closed", id: 99)])

    static func learn(
        _ room: Room = build, from windows: [RoomLiveWindow] = sideBySide, keeping kept: [RoomWindow] = [],
        spansDisplays: Bool = false, minimums: [CGSize] = [.zero, .zero], keepsOrder: Bool
    ) -> (room: Room, reading: RoomArrangement.Reading) {
        RoomArrangement.learn(
            room, from: windows, keeping: kept, on: screen(monitor, uuid: "MONITOR"),
            spansDisplays: spansDisplays,
            gap: gap, minimums: minimums, keepsOrder: keepsOrder)
    }

    @Test func rememberingReadsTheLayoutAndPutsTheMainSpotFirstKeepingClosedWindows() {
        let remembered = Self.learn(keeping: Self.build.windows, keepsOrder: false)
        #expect(remembered.reading.kind == .columns)
        #expect(remembered.room.windows.map(\.bundleID) == ["app.b", "app.a", "app.gone"])
    }

    @Test func aRememberedLayoutIsKeptForThisDisplayOnlyWhateverItsCase() {
        let remembered = Self.learn(keeping: Self.build.windows, keepsOrder: false)
        #expect(remembered.room.layout(onDisplay: "monitor") == .columns)
        #expect(remembered.room.layout(onDisplay: "laptop") == .auto, "other displays keep the room's layout")
    }

    @Test func rememberingAgainNeverDuplicatesAMember() {
        let remembered = Self.learn(keeping: Self.build.windows, keepsOrder: false)
        let again = Self.learn(remembered.room, keeping: [Self.build.windows[0]], keepsOrder: false)
        #expect(again.room.windows.count == 3)
    }

    @MainActor @Test func anUnavailableMemberCanBeRemovedWithoutLosingOtherPicks() {
        let session = RoomSession()
        let app = RoomSession.Pick.app(.init(bundleID: "app.gone", name: "Closed", url: nil))
        let other = RoomSession.Pick.window(handle: 0)
        session.present(
            .init(
                screens: [], windows: Self.sideBySide,
                unavailableApps: ["app.gone": .apiDisabled], elements: [:]), parked: [])
        session.beginPicking(named: "Build", editing: Self.build.id, picked: [app, other])
        #expect(session.keepsUnavailableMember(of: Self.build))
        session.togglePick(app)
        #expect(session.picked == [other])
        #expect(!session.keepsUnavailableMember(of: Self.build))
    }

    @Test func thePickersOrderWinsAndReplacesTheSet() {
        #expect(Self.learn(keepsOrder: true).room.windows.map(\.bundleID) == ["app.a", "app.b"])
    }

    @Test func pickingLooseWindowsLetsAutoTidyThem() {
        let cascade = (0..<2).map {
            Self.live($0, "app.\($0)", frame: CGRect(x: 100 + 40 * $0, y: 100, width: 900, height: 700))
        }
        #expect(Self.learn(from: cascade, minimums: [], keepsOrder: true).reading.kind == .auto)
    }

    @Test func windowsFromSeveralDisplaysHaveNoArrangementToRead() {
        #expect(Self.learn(spansDisplays: true, minimums: [], keepsOrder: false).reading.kind == .auto)
    }

    @Test func aCustomReadingStoresEachCellAndAUnitFrameResolvesBack() {
        let windows = Self.looseCustom.enumerated().map {
            Self.live($0.offset, "app.\($0.offset)", frame: $0.element)
        }
        let learned = Self.learn(from: windows, minimums: [], keepsOrder: false)
        #expect(learned.room.windows.prefix(3).allSatisfy { $0.cell != nil })
        #expect(learned.room.windows[0].frame(in: Self.monitor) == Self.looseCustom[0])
    }

    // MARK: Matching windows

    @Test func theWindowIDWinsOverTheTitle() {
        let assigned = RoomWindowMatcher.assign(
            [Self.window("chrome", title: "Old title", id: 42)],
            to: [
                Self.live(0, "chrome", title: "Old title", id: 7),
                Self.live(1, "chrome", title: "Other", id: 42)
            ])
        #expect(assigned == [0: 1])
    }

    @Test func afterARelaunchTitlesFindTheWindows() {
        let assigned = RoomWindowMatcher.assign(
            [
                Self.window("figma", title: "Design — Flows v3", id: 1),
                Self.window("figma", title: "Portfolio — Case studies", id: 2)
            ],
            to: [
                Self.live(0, "figma", title: "Portfolio — Case studies", id: 90),
                Self.live(1, "figma", title: "Design — Flows v4", id: 91)
            ])
        #expect(assigned == [0: 1, 1: 0])
    }

    @Test func noWindowIsUsedTwice() {
        let assigned = RoomWindowMatcher.assign(
            [
                Self.window("chrome", title: "A"), Self.window("chrome", title: "B"),
                Self.window("chrome", title: "C")
            ],
            to: [Self.live(0, "chrome", title: "Z", id: 1), Self.live(1, "chrome", title: "B", id: 2)])
        #expect(assigned[1] == 1)
        #expect(assigned.count == 2)
        #expect(Set(assigned.values).count == 2)
    }

    @Test func anotherAppsWindowNeverMatches() {
        #expect(
            RoomWindowMatcher.assign(
                [Self.window("teams", title: "Chat")], to: [Self.live(0, "chrome", title: "Chat", id: 1)]
            ).isEmpty)
    }

    @Test func aFreeWindowBeatsAnotherRoomsAndWithNoneFreeAnyFillsIt() {
        let saved = Self.window("chrome", title: "Project A", id: 1)
        let claimed = Self.live(0, "chrome", title: "Project B", id: 20)
        let free = Self.live(1, "chrome", title: "New Tab", id: 30)
        #expect(RoomWindowMatcher.assign([saved], to: [claimed, free], claimed: [20]) == [0: 1])
        #expect(RoomWindowMatcher.assign([saved], to: [claimed], claimed: [20]) == [0: 0])
    }

    @Test(arguments: [
        ("Report — draft 3", "Report — draft 4", true), ("Café Notes", "cafe notes", true),
        ("abc", "abc", false),
        ("Inbox", "Calendar", false)
    ])
    func titlesAreSimilarWhenNearFoldingCaseAndAccentsButNeverWhenVeryShort(
        _ first: String, _ second: String, _ similar: Bool
    ) {
        #expect(RoomWindowMatcher.isSimilar(first, second) == similar)
    }

    // MARK: Parking

    static let laptopScreen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    static let parkedWindow = CGSize(width: 1000, height: 700)

    @Test func withNothingAroundAWindowParksBottomRightAndADisplayToTheRightSendsItLeft() {
        let screen = CGRect(x: 0, y: 25, width: 1728, height: 1092)
        let size = CGSize(width: 800, height: 600)
        #expect(RoomParking.origin(for: size, on: screen, avoiding: []) == CGPoint(x: 1727, y: 1116))
        #expect(
            RoomParking.origin(
                for: size, on: screen, avoiding: [CGRect(x: 1728, y: 0, width: 2560, height: 1440)])
                == CGPoint(x: -799, y: 1116))
    }

    @Test(arguments: [
        CGRect(x: -823, y: -1418, width: 3360, height: 1418),
        CGRect(x: 1728, y: 0, width: 2560, height: 1440),
        CGRect(x: 0, y: 1117, width: 2560, height: 1440), CGRect(x: -2560, y: 0, width: 2560, height: 1440)
    ])
    func parkingAvoidsANeighbourDisplayAndLeavesASliverOnTheLaptop(_ other: CGRect) {
        let parked = CGRect(
            origin: RoomParking.origin(for: Self.parkedWindow, on: Self.laptopScreen, avoiding: [other]),
            size: Self.parkedWindow)
        #expect(!parked.intersects(other))
        #expect(Self.laptopScreen.intersects(parked))
    }

    @Test func boxedInTheLeastBadCornerStillKeepsASliver() {
        let boxedIn = [
            CGRect(x: 1728, y: -2000, width: 3000, height: 5000),
            CGRect(x: -3000, y: -2000, width: 3000, height: 5000)
        ]
        let cornered = CGRect(
            origin: RoomParking.origin(for: Self.parkedWindow, on: Self.laptopScreen, avoiding: boxedIn),
            size: Self.parkedWindow)
        #expect(Self.laptopScreen.intersects(cornered))
    }

    @Test func aWayBackToAGoneDisplayComesHomeAndOneOnScreenIsKept() {
        let gone = CGRect(x: 500, y: -1200, width: 2000, height: 900)
        #expect(Self.laptopScreen.contains(RoomParking.returnFrame(for: gone, screens: [Self.laptopScreen])))
        let onLaptop = CGRect(x: 100, y: 100, width: 800, height: 600)
        #expect(RoomParking.returnFrame(for: onLaptop, screens: [Self.laptopScreen]) == onLaptop)
    }

    // MARK: The plan

    static let buildRoom = Room(
        name: "Build",
        windows: [
            window("editor", title: "main.swift", id: 1), window("browser", title: "Docs", id: 2),
            window("gone")
        ])
    static let desktop = [
        live(0, "browser", title: "Docs", id: 2), live(1, "browser", title: "Mail", id: 3),
        live(2, "editor", title: "main.swift", id: 1), live(3, "chat", title: "Team", id: 4),
        live(4, "browser", title: "Old", id: 5, minimized: true),
        live(5, "com.apple.finder", title: "Desktop", id: 6)
    ]

    static func plan(
        _ room: Room, on display: WindowLayoutScreen = screen(area), minimums: [String: CGSize] = [:]
    )
        -> RoomPlan
    {
        RoomPlan.make(room, windows: desktop, on: display, gap: gap, minimums: minimums)
    }

    @Test func eachRoomWindowTakesItsOwnWindowInTheRoomsOrderAndLayout() {
        let plan = Self.plan(Self.buildRoom)
        #expect(plan.placements.map(\.index) == [0, 1])
        #expect(plan.placements.map(\.handle) == [2, 0])
        #expect(
            plan.placements.map(\.frame)
                == RoomLayoutEngine.frames(count: 2, kind: .auto, in: Self.area, gap: Self.gap))
    }

    @Test func anUnreadableMemberKeepsAllowedPlacementsWithoutParkingOrHiding() {
        let plan = RoomPlan.make(
            Self.buildRoom, windows: Self.desktop, on: Self.screen(Self.area), gap: Self.gap,
            minimums: [:], unavailableApps: ["gone"])
        #expect(plan.placements.map(\.handle) == [2, 0])
        #expect(plan.parks.isEmpty)
        #expect(!plan.canHideApps)
    }

    @Test func aClosedWindowIsMissingAndOnlyRoomAppsStayVisible() {
        let plan = Self.plan(Self.buildRoom)
        #expect(plan.canHideApps)
        #expect(plan.missing == [2], "missing, not guessed")
        #expect(plan.parks == [1, 5], "other windows of room apps park, and so does the desktop's")
        #expect(plan.keeps == ["editor", "browser", "gone", "com.apple.finder"])
    }

    @Test func aLayoutChosenForThisDisplayAppliesHereAndNowhereElse() {
        var columns = Self.buildRoom
        columns.layoutsByDisplay["display-a"] = .columns
        #expect(
            Self.plan(columns).placements.map(\.frame)
                == RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: Self.gap))
        #expect(
            Self.plan(columns, on: Self.screen(Self.area, uuid: "other")).placements.map(\.frame)
                == Self.plan(Self.buildRoom).placements.map(\.frame))
    }

    @Test func asArrangedResolvesTheUnitFrameAndFallsBackToAutoWhenTooBig() {
        var saved = Room(name: "Saved", windows: [Self.window("editor", id: 1)], layout: .saved)
        saved.windows[0].unitFrame = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        #expect(Self.plan(saved).placements.first?.frame == saved.windows[0].frame(in: Self.area))
        saved.windows[0].unitFrame = CGRect(x: 0, y: 0, width: 2, height: 2)
        #expect(Self.plan(saved).placements.first?.frame == Self.canvas(Self.area))
    }

    @Test func aCustomLayoutMissingAWindowFallsBackToAuto() {
        var custom = Room(
            name: "Custom", windows: [Self.window("editor", id: 1), Self.window("gone")], layout: .custom)
        custom.windows[0].cell = Cell(column: 0, columns: 6, row: 0, rows: 12)
        custom.windows[1].cell = Cell(column: 6, columns: 6, row: 0, rows: 12)
        #expect(Self.plan(custom).placements.first?.frame == Self.canvas(Self.area))
    }

    @Test func aLayoutThatNoLongerFitsFallsBackToAuto() {
        let big = CGSize(width: 1500, height: 900)
        var columns = Self.buildRoom
        columns.layout = .columns
        #expect(
            Self.plan(columns, minimums: ["editor": big, "browser": big]).placements.map(\.frame)
                == RoomLayoutEngine.frames(
                    count: 2, kind: .auto, in: Self.area, gap: Self.gap, minimums: [big, big]))
    }

    // MARK: Tab's choices

    static let three = Room(name: "Three", windows: (0..<3).map { window("app.\($0)", id: UInt32($0 + 1)) })
    static let threeLive = (0..<3).map { live($0, "app.\($0)", id: UInt32($0 + 1)) }

    static func choices(_ room: Room) -> [RoomLayoutKind] {
        RoomPlan.layoutChoices(for: room, windows: threeLive, on: screen(monitor), gap: gap, minimums: [:])
    }

    @Test func autoLeadsAndOnlyDistinctTidyLayoutsFollow() {
        let choices = Self.choices(Self.three)
        #expect(choices.first == .auto && choices.count > 1)
        #expect(!choices.contains(.focus), "Focus hides while it looks exactly like Auto")
        #expect(!choices.contains(.stack), "Stack hides while something tidier fits")
        #expect(!choices.contains(.saved) && !choices.contains(.custom), "Tab never invents an arrangement")
    }

    @Test func everyOfferedLayoutLooksUnlikeTheOthers() {
        var seen: [[CGRect]] = []
        for kind in Self.choices(Self.three) where kind != .auto {
            let frames = RoomPlan.frames(
                for: Self.three, indices: [0, 1, 2], kind: kind, in: Self.monitor, gap: Self.gap,
                minimums: [.zero, .zero, .zero])
            #expect(!seen.contains(frames), "\(kind)")
            seen.append(frames)
        }
    }

    @Test func oneWindowOffersAutoAlone() {
        #expect(Self.choices(Room(name: "One", windows: [Self.window("app.0", id: 1)])) == [.auto])
    }

    @Test func theCurrentLayoutStaysAmongTheChoices() {
        var stacked = Self.three
        stacked.layout = .stack
        #expect(Self.choices(stacked).contains(.stack))
    }

    @Test(arguments: [
        (RoomLayoutKind.auto, [RoomLayoutKind.auto, .focus, .grid], false, RoomLayoutKind?.some(.focus)),
        (.auto, [.auto, .focus, .grid], true, .grid), (.columns, [.auto, .focus], false, .focus),
        (.auto, [.auto], false, nil)
    ])
    func tabStepsThroughTheChoicesAndShiftTabWrapsBack(
        _ current: RoomLayoutKind, _ choices: [RoomLayoutKind], _ backwards: Bool, _ next: RoomLayoutKind?
    ) {
        #expect(RoomPlan.nextLayout(after: current, in: choices, backwards: backwards) == next)
    }
}
