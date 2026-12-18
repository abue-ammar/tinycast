import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Commands")
    struct WindowCommandTests {
        typealias Screen = WindowPlacementEngine.Screen

        /// The reference display: origin at the AX origin, evenly divisible by halves and thirds.
        static let mainScreen = screen(1, CGRect(x: 0, y: 0, width: 1440, height: 900))
        static let window = CGRect(x: 100, y: 100, width: 600, height: 400)

        // MARK: Catalog

        @Test func theCatalogHoldsEveryAgreedCommandOnceInOrder() {
            #expect(WindowCommandCatalog.all.count == 39)
            #expect(WindowCommandCatalog.all.map(\.id) == WindowCommand.ID.allCases)
        }

        @Test func namesAreUniqueAndNoNameOrSymbolIsEmpty() {
            let commands = WindowCommandCatalog.all
            #expect(Set(commands.map { $0.name.lowercased() }).count == commands.count)
            #expect(commands.allSatisfy { !$0.name.isEmpty })
            #expect(commands.allSatisfy { !$0.sfSymbol.isEmpty })
        }

        @Test(arguments: WindowCommandCatalog.all)
        func aCommandRoundTripsThroughItsNamespacedIDs(_ command: WindowCommand) {
            #expect(WindowCommandCatalog.command(forEntryID: command.entryID) == command)
            #expect(WindowCommandCatalog.command(id: command.id) == command)
            #expect(command.entryID.hasPrefix("window-command:"))
        }

        @Test(arguments: ["window-command:unknown", "system-action:sleep"])
        func anEntryIDThatIsNoCommandIsNotClaimed(_ entryID: String) {
            #expect(WindowCommandCatalog.command(forEntryID: entryID) == nil)
        }

        @Test func onlyTheFiveHalvesCycleOnRepeat() {
            let cycling = Set(WindowCommandCatalog.all.filter(\.cyclesOnRepeat).map(\.id))
            #expect(cycling == [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .centerHalf])
        }

        @Test func onlyTheNudgesAndEdgeMovesLeaveTheSizeAlone() {
            let moveOnly = Set(WindowCommandCatalog.all.filter { !$0.resizes }.map(\.id))
            #expect(
                moveOnly == [
                    .moveLeft, .moveRight, .moveUp, .moveDown, .moveToLeftEdge, .moveToRightEdge,
                    .moveToTopEdge,
                    .moveToBottomEdge
                ])
        }

        static let kinds: [(WindowCommand.Kind, Set<WindowCommand.ID>)] = [
            (.fullscreen, [.toggleFullscreen]), (.restore, [.restore]), (.space, [.previousSpace, .nextSpace])
        ]

        @Test(arguments: kinds)
        func aKindBelongsToItsCommandsAlone(_ kind: WindowCommand.Kind, _ ids: Set<WindowCommand.ID>) {
            #expect(Set(WindowCommandCatalog.all.filter { $0.kind == kind }.map(\.id)) == ids)
        }

        /// The mover writes nothing for a Space switch, and branches on fullscreen before asking.
        @Test(arguments: [WindowCommand.ID.previousSpace, .nextSpace, .toggleFullscreen])
        func aCommandWithNoGeometryResolvesNoPlacement(_ command: WindowCommand.ID) {
            let input = WindowPlacementEngine.Input(
                command: command, windowFrame: Self.mainScreen.frame, screens: [Self.mainScreen])
            #expect(WindowPlacementEngine.placement(for: input) == nil)
            #expect(Self.frame(command) == nil)
        }

        @Test func groupingLosesNoCommandAndKeepsDeclarationOrder() {
            let grouped = WindowCommandCatalog.grouped()
            #expect(grouped.flatMap(\.commands).count == WindowCommandCatalog.all.count)
            #expect(grouped.map(\.group) == WindowCommand.Group.allCases)
        }

        @Test(arguments: [
            (WindowCommand.Group.halves, 4), (.quarters, 4), (.fourths, 2), (.thirds, 5), (.sizing, 11),
            (.moving, 10), (.spaces, 2)
        ])
        func aSettingsGroupListsItsCommands(_ group: WindowCommand.Group, _ count: Int) {
            #expect(WindowCommandCatalog.grouped().first { $0.group == group }?.commands.count == count)
        }

        @Test func halvesAreTilesAndFreeFloatingCommandsAreNot() {
            #expect(WindowPlacementEngine.isTileCommand(.leftHalf))
            #expect(WindowPlacementEngine.isTileCommand(.centerHalf))
            #expect(!WindowPlacementEngine.isTileCommand(.maximize))
            #expect(!WindowPlacementEngine.isTileCommand(.moveLeft))
        }

        // MARK: Convention lock

        /// AX space: +Y points down, so the top half starts at the visible frame's minY.
        @Test func theTopIsTheVisibleFramesMinY() {
            #expect(Self.frame(.topHalf)?.minY == Self.mainScreen.visibleFrame.minY)
            #expect(Self.frame(.bottomHalf)?.maxY == Self.mainScreen.visibleFrame.maxY)
            #expect(Self.frame(.topLeftQuarter)?.minY == Self.mainScreen.visibleFrame.minY)
        }

        // MARK: Tiling

        static let tiles: [(WindowCommand.ID, CGRect)] = [
            (.leftHalf, CGRect(x: 0, y: 0, width: 720, height: 900)),
            (.rightHalf, CGRect(x: 720, y: 0, width: 720, height: 900)),
            (.topHalf, CGRect(x: 0, y: 0, width: 1440, height: 450)),
            (.bottomHalf, CGRect(x: 0, y: 450, width: 1440, height: 450)),
            (.topLeftQuarter, CGRect(x: 0, y: 0, width: 720, height: 450)),
            (.topRightQuarter, CGRect(x: 720, y: 0, width: 720, height: 450)),
            (.bottomLeftQuarter, CGRect(x: 0, y: 450, width: 720, height: 450)),
            (.bottomRightQuarter, CGRect(x: 720, y: 450, width: 720, height: 450)),
            (.firstThreeFourths, CGRect(x: 0, y: 0, width: 1080, height: 900)),
            (.lastThreeFourths, CGRect(x: 360, y: 0, width: 1080, height: 900)),
            (.firstThird, CGRect(x: 0, y: 0, width: 480, height: 900)),
            (.centerThird, CGRect(x: 480, y: 0, width: 480, height: 900)),
            (.lastThird, CGRect(x: 960, y: 0, width: 480, height: 900)),
            (.firstTwoThirds, CGRect(x: 0, y: 0, width: 960, height: 900)),
            (.lastTwoThirds, CGRect(x: 480, y: 0, width: 960, height: 900)),
            (.centerHalf, CGRect(x: 360, y: 0, width: 720, height: 900)),
            (.centerTwoThirds, CGRect(x: 240, y: 0, width: 960, height: 900))
        ]

        @Test(arguments: tiles)
        func aTileLandsOnItsExactFrame(_ command: WindowCommand.ID, _ expected: CGRect) {
            #expect(Self.frame(command) == expected)
        }

        @Test func theFourQuartersCoverTheScreenWithoutOverlapping() throws {
            let quarters = try [
                WindowCommand.ID.topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter
            ]
            .map { try #require(Self.frame($0)) }
            #expect(quarters.reduce(CGRect.null) { $0.union($1) } == Self.mainScreen.visibleFrame)
            #expect(!Self.anyOverlap(quarters))
        }

        @Test func theTwoThreeFourthsCoverTheScreenAndShareTheCentreHalf() throws {
            let first = try #require(Self.frame(.firstThreeFourths))
            let last = try #require(Self.frame(.lastThreeFourths))
            #expect(first.union(last) == Self.mainScreen.visibleFrame)
            #expect(first.intersection(last) == Self.frame(.centerHalf), "all three share the quarter grid")
        }

        @Test(arguments: [
            (WindowCommand.ID.firstThird, WindowCommand.ID.lastTwoThirds), (.firstTwoThirds, .lastThird)
        ])
        func aThirdAndTheOtherTwoThirdsPartitionTheScreen(
            _ first: WindowCommand.ID, _ second: WindowCommand.ID
        ) throws {
            let union = try #require(Self.frame(first)).union(try #require(Self.frame(second)))
            #expect(union == Self.mainScreen.visibleFrame)
        }

        // MARK: Size cycle

        static let sizeSteps: [(WindowCommand.ID, Int, WindowCommand.ID)] = [
            (.leftHalf, 1, .firstThird), (.leftHalf, 2, .firstTwoThirds), (.leftHalf, 3, .leftHalf),
            (.rightHalf, 1, .lastThird), (.rightHalf, 2, .lastTwoThirds), (.centerHalf, 1, .centerThird),
            (.centerHalf, 2, .centerTwoThirds), (.centerHalf, 3, .centerHalf),
            (.leftHalf, -1, .firstTwoThirds)
        ]

        @Test(arguments: sizeSteps)
        func aSizeCycleStepLandsOnItsTile(
            _ command: WindowCommand.ID, _ step: Int, _ tile: WindowCommand.ID
        ) throws {
            let expected = try #require(Self.frame(tile))
            #expect(Self.frame(command, step: step, cycle: .sizes) == expected)
        }

        @Test(arguments: [
            (WindowCommand.ID.topHalf, 1, CGRect(x: 0, y: 0, width: 1440, height: 300)),
            (.topHalf, 2, CGRect(x: 0, y: 0, width: 1440, height: 600)),
            (.bottomHalf, 1, CGRect(x: 0, y: 600, width: 1440, height: 300)),
            (.bottomHalf, 2, CGRect(x: 0, y: 300, width: 1440, height: 600))
        ])
        func aVerticalHalfCyclesThroughVerticalThirds(
            _ command: WindowCommand.ID, _ step: Int, _ expected: CGRect
        ) {
            #expect(Self.frame(command, step: step, cycle: .sizes) == expected)
        }

        @Test func theCentreHalfsFirstStepSharesTheCentreThirdsGaps() throws {
            let expected = try #require(Self.frame(.centerThird, gap: 10))
            #expect(Self.frame(.centerHalf, gap: 10, step: 1, cycle: .sizes) == expected)
        }

        @Test(arguments: 0...5)
        func aStepIsIgnoredWhereNothingCycles(_ step: Int) throws {
            let third = try #require(Self.frame(.firstThird))
            let maximized = try #require(Self.frame(.maximize))
            let half = try #require(Self.frame(.leftHalf))
            #expect(Self.frame(.firstThird, step: step, cycle: .sizes) == third)
            #expect(Self.frame(.maximize, step: step, cycle: .sizes) == maximized)
            #expect(Self.frame(.leftHalf, step: step) == half, "cycling is off")
        }

        // MARK: Non-divisible widths

        /// 1366 is the tie case for fourths: a quarter of it lands exactly on .5.
        static let oddWidths: [CGFloat] = [1441, 1000, 1367, 1366]

        @Test(arguments: oddWidths)
        func thirdsShareExactEdgesAndCoverAnOddWidth(_ width: CGFloat) throws {
            let screen = Self.screen(9, CGRect(x: 0, y: 0, width: width, height: 901))
            let first = try #require(Self.frame(.firstThird, on: screen))
            let center = try #require(Self.frame(.centerThird, on: screen))
            let last = try #require(Self.frame(.lastThird, on: screen))
            #expect(first.maxX == center.minX)
            #expect(center.maxX == last.minX)
            #expect(first.union(center).union(last) == screen.visibleFrame)
        }

        @Test(arguments: oddWidths)
        func halvesShareExactEdgesAndDifferByAtMostAPoint(_ width: CGFloat) throws {
            let screen = Self.screen(9, CGRect(x: 0, y: 0, width: width, height: 901))
            let left = try #require(Self.frame(.leftHalf, on: screen))
            let right = try #require(Self.frame(.rightHalf, on: screen))
            #expect(left.maxX == right.minX)
            #expect(left.union(right) == screen.visibleFrame)
            #expect(abs(left.width - right.width) <= 1)
            let top = try #require(Self.frame(.topHalf, on: screen))
            let bottom = try #require(Self.frame(.bottomHalf, on: screen))
            #expect(top.maxY == bottom.minY, "the odd 901 height splits on an exact edge too")
        }

        @Test(arguments: oddWidths)
        func theThreeFourthsStayWithinAPointOfAnOddWidthsQuarters(_ width: CGFloat) throws {
            let screen = Self.screen(9, CGRect(x: 0, y: 0, width: width, height: 901))
            let first = try #require(Self.frame(.firstThreeFourths, on: screen))
            let last = try #require(Self.frame(.lastThreeFourths, on: screen))
            #expect(abs(first.width - last.width) <= 1)
            #expect(abs(first.width - width * 0.75) <= 1)
            #expect(first.union(last) == screen.visibleFrame)
        }

        // MARK: Portrait displays

        static let portrait = screen(8, CGRect(x: 0, y: 0, width: 900, height: 1440))

        @Test(arguments: [
            (WindowCommand.ID.firstThird, CGRect(x: 0, y: 0, width: 900, height: 480)),
            (.centerThird, CGRect(x: 0, y: 480, width: 900, height: 480)),
            (.lastThird, CGRect(x: 0, y: 960, width: 900, height: 480)),
            (.firstTwoThirds, CGRect(x: 0, y: 0, width: 900, height: 960)),
            (.lastTwoThirds, CGRect(x: 0, y: 480, width: 900, height: 960)),
            (.centerTwoThirds, CGRect(x: 0, y: 240, width: 900, height: 960)),
            (.centerHalf, CGRect(x: 0, y: 360, width: 900, height: 720)),
            (.firstThreeFourths, CGRect(x: 0, y: 0, width: 900, height: 1080)),
            (.lastThreeFourths, CGRect(x: 0, y: 360, width: 900, height: 1080))
        ])
        func aPortraitDisplayStacksItsThirdsAndFourths(_ command: WindowCommand.ID, _ expected: CGRect) {
            #expect(Self.frame(command, on: Self.portrait) == expected)
        }

        @Test func aPortraitLastThirdPinsItsBottomEdge() {
            #expect(
                Self.placement(.lastThird, on: Self.portrait)?.anchor
                    == WindowPlacementEngine.Anchor(horizontal: .min, vertical: .max))
        }

        @Test func portraitThirdsLeaveExactlyTheGapBetweenRows() throws {
            let first = try #require(Self.frame(.firstThird, on: Self.portrait, gap: 10))
            let center = try #require(Self.frame(.centerThird, on: Self.portrait, gap: 10))
            #expect(first.maxY + 10 == center.minY)
        }

        @Test func aSideNamedCommandKeepsItsSideOnAPortraitDisplay() {
            #expect(Self.frame(.leftHalf, on: Self.portrait) == CGRect(x: 0, y: 0, width: 450, height: 1440))
        }

        @Test(arguments: [(1, WindowCommand.ID.centerThird), (2, .centerTwoThirds)])
        func theCentreHalfStillCyclesOnAPortraitDisplay(_ step: Int, _ tile: WindowCommand.ID) throws {
            let expected = try #require(Self.frame(tile, on: Self.portrait))
            #expect(Self.frame(.centerHalf, on: Self.portrait, step: step, cycle: .sizes) == expected)
        }

        @Test func aSquareDisplayKeepsTheThirdsSideBySide() {
            let square = Self.screen(9, CGRect(x: 0, y: 0, width: 1200, height: 1200))
            #expect(Self.frame(.firstThird, on: square) == CGRect(x: 0, y: 0, width: 400, height: 1200))
        }

        @Test func theDockDoesNotTurnADisplaysOrientation() {
            let sideDock = Self.screen(
                10, CGRect(x: 0, y: 0, width: 1240, height: 1200),
                visible: CGRect(x: 80, y: 25, width: 1160, height: 1175))
            #expect(
                Self.frame(.firstThird, on: sideDock)?.height == 1175,
                "a landscape display stays side by side")
            let bottomDock = Self.screen(
                11, CGRect(x: 0, y: 0, width: 1200, height: 1240),
                visible: CGRect(x: 0, y: 25, width: 1200, height: 1145))
            #expect(
                Self.frame(.firstThird, on: bottomDock)?.width == 1200, "a portrait display stays stacked")
        }

        @Test func aRememberedThirdFollowsTheDestinationsOrientationAndComesBack() throws {
            let rotated = Self.screen(2, CGRect(x: 1440, y: 0, width: 900, height: 1440))
            let trip = try Self.sequence(
                [(.firstThird, true), (.nextDisplay, true), (.previousDisplay, true)], from: Self.window,
                on: [Self.mainScreen, rotated])
            #expect(trip[1] == CGRect(x: 1440, y: 0, width: 900, height: 480))
            #expect(trip[2] == trip[0], "a third keeps its shape across a round trip")
        }

        // MARK: Off-origin displays

        @Test func aDisplayAboveAndRightOfThePrimaryTilesFromItsOwnOrigin() {
            let high = Self.screen(2, CGRect(x: 1920, y: -300, width: 2560, height: 1440))
            let window = CGRect(x: 2000, y: 0, width: 400, height: 300)
            #expect(
                Self.frame(.leftHalf, on: high, window: window)
                    == CGRect(x: 1920, y: -300, width: 1280, height: 1440))
            #expect(
                Self.frame(.topHalf, on: high, window: window)?.minY == -300, "a negative minY is honoured")
        }

        @Test func aNegativeXDisplayTilesAndMaximizesFromItsOwnOrigin() {
            let low = Self.screen(3, CGRect(x: -1440, y: 200, width: 1440, height: 900))
            let window = CGRect(x: -1000, y: 300, width: 400, height: 300)
            #expect(
                Self.frame(.rightHalf, on: low, window: window)
                    == CGRect(x: -720, y: 200, width: 720, height: 900))
            #expect(Self.frame(.maximize, on: low, window: window) == low.visibleFrame)
        }

        @Test func tilesRespectAReservedVisibleFrame() {
            let reserved = Self.screen(
                4, CGRect(x: 0, y: 0, width: 1440, height: 900),
                visible: CGRect(x: 0, y: 25, width: 1440, height: 800))
            #expect(Self.frame(.topHalf, on: reserved) == CGRect(x: 0, y: 25, width: 1440, height: 400))
            #expect(Self.frame(.maximize, on: reserved) == reserved.visibleFrame, "never over the menu bar")
        }

        // MARK: Building inputs and reading results

        static func screen(_ id: Int, _ frame: CGRect, visible: CGRect? = nil) -> Screen {
            Screen(id: id, frame: frame, visibleFrame: visible ?? frame)
        }

        static func placement(
            _ command: WindowCommand.ID, on screen: Screen = mainScreen, window: CGRect = window,
            gap: CGFloat = 0,
            step: Int = 0, cycle: WindowCycle = .off, restore: CGRect? = nil,
            lastTile: WindowCommand.ID? = nil,
            allScreens: [Screen]? = nil
        ) -> WindowPlacementEngine.Placement? {
            WindowPlacementEngine.placement(
                for: WindowPlacementEngine.Input(
                    command: command, windowFrame: window, screens: allScreens ?? [screen], gap: gap,
                    step: step,
                    cycle: cycle, restoreFrame: restore, lastTileCommand: lastTile))
        }

        static func frame(
            _ command: WindowCommand.ID, on screen: Screen = mainScreen, window: CGRect = window,
            gap: CGFloat = 0,
            step: Int = 0, cycle: WindowCycle = .off, restore: CGRect? = nil,
            lastTile: WindowCommand.ID? = nil,
            allScreens: [Screen]? = nil
        ) -> CGRect? {
            placement(
                command, on: screen, window: window, gap: gap, step: step, cycle: cycle, restore: restore,
                lastTile: lastTile, allScreens: allScreens)?.frame
        }

        static func anyOverlap(_ frames: [CGRect]) -> Bool {
            frames.indices.contains { i in
                frames.indices.contains { j in j > i && frames[i].intersects(frames[j]) }
            }
        }
    }
}
