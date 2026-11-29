import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowCommandTests {
    static let largeRight = screen(2, CGRect(x: 1440, y: 0, width: 2560, height: 1440))
    /// Deliberately out of order, to prove the ordering is derived and not inherited.
    static let mixed = [largeRight, mainScreen]
    static let leftHalfOnMain = CGRect(x: 0, y: 0, width: 720, height: 900)
    static let leftHalfOnLarge = CGRect(x: 1440, y: 0, width: 1280, height: 1440)

    // MARK: Moving between displays

    @Test(arguments: [WindowCommand.ID.nextDisplay, .previousDisplay])
    func oneDisplayMakesADisplayMoveANoOp(_ command: WindowCommand.ID) {
        #expect(Self.frame(command) == nil)
    }

    @Test func displaysOrderLeftToRight() {
        #expect(WindowPlacementEngine.ordered(Self.mixed).map(\.id) == [1, 2])
    }

    @Test func aLeftHalfMapsProportionallyOntoALargerDisplayAndBack() throws {
        let moved = try #require(
            Self.frame(.nextDisplay, window: Self.leftHalfOnMain, allScreens: Self.mixed))
        #expect(moved == Self.leftHalfOnLarge)
        #expect(Self.largeRight.visibleFrame.contains(moved))
        #expect(
            Self.frame(.previousDisplay, window: Self.leftHalfOnLarge, allScreens: Self.mixed)
                == Self.leftHalfOnMain)
    }

    @Test(arguments: [
        (WindowCommand.ID.previousDisplay, leftHalfOnMain, 2), (.nextDisplay, leftHalfOnLarge, 1)
    ])
    func aMoveOffTheEndWrapsToTheOtherEnd(_ command: WindowCommand.ID, _ window: CGRect, _ screenID: Int) {
        #expect(Self.placement(command, window: window, allScreens: Self.mixed)?.screenID == screenID)
    }

    @Test(arguments: [(WindowCommand.ID.leftHalf, 10.0), (.firstThird, 0)])
    func aRememberedTileIsReDerivedExactlyOnTheDestination(_ tile: WindowCommand.ID, _ gap: CGFloat) throws {
        let window = try #require(Self.frame(tile))
        let expected = try #require(Self.frame(tile, on: Self.largeRight, gap: gap))
        #expect(
            Self.frame(.nextDisplay, window: window, gap: gap, lastTile: tile, allScreens: Self.mixed)
                == expected)
    }

    @Test func aMoveThatKeptPointsLeavesNoTileForTheNextMoveToReDerive() throws {
        let landed = try Self.sequence(
            [(.leftHalf, true), (.nextDisplay, false), (.nextDisplay, true)], from: Self.window,
            on: Self.mixed)
        #expect(landed[2] == CGRect(x: 0, y: 0, width: 405, height: 563))
    }

    @Test func aMaximizedWindowFillsTheDestinationWithTheSameGapAndComesBack() throws {
        let onMain = try #require(Self.frame(.maximize, gap: 16))
        let onLarge = try #require(Self.frame(.nextDisplay, window: onMain, gap: 16, allScreens: Self.mixed))
        #expect(onLarge == Self.frame(.maximize, on: Self.largeRight, gap: 16))
        #expect(Self.frame(.previousDisplay, window: onLarge, gap: 16, allScreens: Self.mixed) == onMain)
    }

    static let quarterOfCanvas = CGRect(x: 368, y: 233, width: 704, height: 434)
    static let quarterOnLarge = CGRect(x: 2088, y: 368, width: 1264, height: 704)

    @Test func aPartialWindowKeepsItsProportionsOfTheCanvasAndComesBackWithoutGrowing() {
        #expect(
            Self.frame(.nextDisplay, window: Self.quarterOfCanvas, gap: 16, allScreens: Self.mixed)
                == Self.quarterOnLarge)
        #expect(
            Self.frame(.previousDisplay, window: Self.quarterOnLarge, gap: 16, allScreens: Self.mixed)
                == Self.quarterOfCanvas)
    }

    @Test(arguments: [(WindowCommand.ID.nextDisplay, quarterOnLarge), (.previousDisplay, quarterOfCanvas)])
    func withoutWrappingAMoveOffTheEndDoesNothing(_ command: WindowCommand.ID, _ window: CGRect) {
        #expect(Self.moved(command, window, wraps: false) == nil)
    }

    @Test func withoutWrappingAMoveBetweenDisplaysStillHappens() {
        #expect(Self.moved(.nextDisplay, Self.quarterOfCanvas, wraps: false) == Self.quarterOnLarge)
    }

    @Test func withoutProportionsAWindowKeepsItsSizeAndItsOffsetFromTheCanvas() {
        #expect(
            Self.moved(.nextDisplay, Self.quarterOfCanvas, keepsProportions: false)
                == CGRect(x: 1808, y: 233, width: 704, height: 434))
    }

    @Test func withoutProportionsAWindowTooBigForTheDestinationIsCappedToIt() {
        let big = CGRect(x: 1456, y: 16, width: 2000, height: 1200)
        #expect(
            Self.moved(.previousDisplay, big, keepsProportions: false)
                == CGRect(x: 0, y: 0, width: 1440, height: 900))
    }

    @Test func withoutProportionsARememberedTileKeepsItsSizeToo() throws {
        let leftHalf = try #require(Self.frame(.leftHalf, gap: 16))
        #expect(
            Self.moved(.nextDisplay, leftHalf, keepsProportions: false, lastTile: .leftHalf)?.size
                == leftHalf.size)
    }

    @Test(arguments: [(1150.0, 1), (1300, 2)])
    func aStraddlingWindowBelongsToTheDisplayShowingMoreOfIt(_ x: CGFloat, _ screenID: Int) {
        let window = CGRect(x: x, y: 0, width: 500, height: 100)
        #expect(WindowPlacementEngine.screen(containing: window, in: Self.mixed)?.id == screenID)
    }

    @Test func aWindowOffEveryDisplayStillResolvesToOne() {
        let lost = CGRect(x: -5000, y: -5000, width: 100, height: 100)
        #expect(WindowPlacementEngine.screen(containing: lost, in: Self.mixed) != nil)
    }

    // MARK: Cycling across displays

    static let twinRight = screen(2, CGRect(x: 1440, y: 0, width: 1440, height: 900))
    static let twins = [twinRight, mainScreen]
    static let onTwinRight = CGRect(x: 1540, y: 100, width: 600, height: 400)

    /// The strip is two half-slots per display, so the length is a plain product.
    @Test(arguments: [
        (WindowCommand.ID.leftHalf, WindowCycle.off, 1), (.leftHalf, .sizes, 3), (.leftHalf, .displays, 4),
        (.maximize, .displays, 1), (.centerHalf, .sizes, 3), (.centerHalf, .displays, 1)
    ])
    func aCycleHasItsLengthOnTwoDisplays(_ command: WindowCommand.ID, _ cycle: WindowCycle, _ length: Int) {
        #expect(Self.length(command, cycle, Self.twins) == length)
    }

    @Test func oneDisplayMakesTheDisplayCycleANoOp() {
        #expect(Self.length(.leftHalf, .displays, [Self.mainScreen]) == 1)
    }

    /// Left walks the strip backwards and Right forwards, so they sweep in opposite directions.
    @Test(arguments: [
        (
            WindowCommand.ID.leftHalf,
            [
                (WindowCommand.ID.leftHalf, 1), (.rightHalf, 2), (.leftHalf, 2), (.rightHalf, 1)
            ]
        ),
        (.rightHalf, [(.rightHalf, 1), (.leftHalf, 2), (.rightHalf, 2), (.leftHalf, 1)])
    ])
    func aHalfWalksTheDisplayStripAndWraps(
        _ command: WindowCommand.ID, _ slots: [(WindowCommand.ID, Int)]
    ) throws {
        let expected = try slots.map { tile, screenID in
            try #require(Self.frame(tile, on: Self.twin(screenID)))
        }
        for (step, slot) in expected.enumerated() {
            #expect(Self.displayStep(command, step) == slot, "step \(step)")
        }
        #expect(Self.displayStep(command, 4) == expected[0], "the cycle wraps")
        #expect(Self.displayStep(command, -1) == expected[3], "a negative step normalises")
    }

    @Test(arguments: [(WindowCommand.ID.topHalf, WindowCommand.ID.bottomHalf), (.bottomHalf, .topHalf)])
    func aVerticalHalfWalksTheSameStripKeepingItsAxis(
        _ command: WindowCommand.ID, _ tile: WindowCommand.ID
    ) throws {
        let expected = try #require(Self.frame(tile, on: Self.twinRight))
        #expect(Self.displayStep(command, 1) == expected)
    }

    @Test(arguments: 0..<3)
    func theSizeCycleStaysOnTheHostDisplay(_ step: Int) throws {
        let expected = try #require(Self.frame(.leftHalf, step: step, cycle: .sizes))
        #expect(Self.frame(.leftHalf, step: step, cycle: .sizes, allScreens: Self.twins) == expected)
    }

    /// Center Half hugs no edge, so the display cycle leaves it centred on its own display.
    @Test(arguments: 0..<4)
    func theCentreHalfIgnoresTheDisplayCycle(_ step: Int) throws {
        let expected = try #require(Self.frame(.centerHalf))
        #expect(Self.displayStep(.centerHalf, step) == expected)
    }

    /// From the second press on, the window sits on a display it was just moved to.
    @Test func realPressesWalkTheStripFromWhereEachLanded() throws {
        let walk = try [
            (WindowCommand.ID.leftHalf, Self.twinRight), (.rightHalf, Self.mainScreen),
            (.leftHalf, Self.mainScreen),
            (.rightHalf, Self.twinRight), (.leftHalf, Self.twinRight)
        ].map { tile, screen in try #require(Self.frame(tile, on: screen)) }
        #expect(try Self.presses(.leftHalf, 5, from: Self.onTwinRight, on: Self.twins).map(\.frame) == walk)
    }

    @Test func anUnpluggedOriginCountsFromTheHost() throws {
        let input = WindowPlacementEngine.Input(
            command: .leftHalf, windowFrame: Self.window, screens: Self.twins, step: 1, cycle: .displays,
            originScreenID: 99)
        let expected = try #require(Self.frame(.rightHalf, on: Self.twinRight))
        #expect(WindowPlacementEngine.placement(for: input)?.frame == expected)
    }

    @Test(arguments: [window, onTwinRight], [WindowCommand.ID.leftHalf, .rightHalf])
    func oneLapOfPressesVisitsEverySlotOnce(_ start: CGRect, _ command: WindowCommand.ID) throws {
        let lap = try Self.presses(
            command, Self.length(command, .displays, Self.twins), from: start, on: Self.twins)
        #expect(Set(lap.map(\.frame)).count == lap.count, "four distinct slots")
        #expect(Set(lap.map(\.screenID)) == [1, 2], "both displays")
    }

    @Test func theDestinationDisplaySanitisesTheGap() throws {
        let narrow = Self.screen(3, CGRect(x: 1440, y: 0, width: 200, height: 900))
        let expected = try #require(Self.frame(.leftHalf, on: narrow, gap: 100))
        #expect(
            Self.frame(.leftHalf, gap: 100, step: 2, cycle: .displays, allScreens: [Self.mainScreen, narrow])
                == expected)
    }

    @Test(
        arguments: WindowCommand.ID.allCases.filter { !WindowCommandCatalog.cyclesOnRepeat.contains($0) },
        WindowCycle.allCases)
    func noModeGivesANonCyclingCommandAChainToWalk(_ command: WindowCommand.ID, _ cycle: WindowCycle) {
        #expect(Self.length(command, cycle, Self.twins) == 1)
    }

    // MARK: Pressing like WindowMover

    static func twin(_ id: Int) -> WindowPlacementEngine.Screen {
        id == 1 ? mainScreen : twinRight
    }

    static func displayStep(_ command: WindowCommand.ID, _ step: Int) -> CGRect? {
        frame(command, step: step, cycle: .displays, allScreens: twins)
    }

    static func length(
        _ command: WindowCommand.ID, _ cycle: WindowCycle, _ screens: [WindowPlacementEngine.Screen]
    ) -> Int {
        WindowPlacementEngine.cycleLength(for: command, screens: screens, cycle: cycle)
    }

    static func moved(
        _ command: WindowCommand.ID, _ window: CGRect, wraps: Bool = true, keepsProportions: Bool = true,
        lastTile: WindowCommand.ID? = nil
    ) -> CGRect? {
        WindowPlacementEngine.placement(
            for: WindowPlacementEngine.Input(
                command: command, windowFrame: window, screens: mixed, gap: 16, lastTileCommand: lastTile,
                wrapsDisplays: wraps, keepsProportions: keepsProportions))?.frame
    }

    /// Presses `command` `count` times under the display cycle, each from where the last landed.
    static func presses(
        _ command: WindowCommand.ID, _ count: Int, from window: CGRect,
        on screens: [WindowPlacementEngine.Screen]
    ) throws -> [WindowPlacementEngine.Placement] {
        let clock = Date(timeIntervalSince1970: 1_000_000)
        var memory = WindowActionMemory<Int>()
        var current = window
        var landed: [WindowPlacementEngine.Placement] = []
        for _ in 0..<count {
            let host = try #require(WindowPlacementEngine.screen(containing: current, in: screens))
            let decision = memory.decide(
                key: 1, command: command, currentFrame: current, currentScreenID: host.id,
                cycleLength: length(command, .displays, screens), now: clock)
            let placement = try #require(
                WindowPlacementEngine.placement(
                    for: WindowPlacementEngine.Input(
                        command: command, windowFrame: current, screens: screens, step: decision.step,
                        cycle: .displays, originScreenID: decision.originScreenID)))
            memory.commit(
                key: 1, command: command, decision: decision, appliedFrame: placement.frame,
                screenID: placement.screenID, now: clock)
            current = placement.frame
            landed.append(placement)
        }
        return landed
    }

    /// Runs each step in order, with Keep aspect ratio as that step sets it.
    static func sequence(
        _ steps: [(WindowCommand.ID, keepsProportions: Bool)], from window: CGRect,
        on screens: [WindowPlacementEngine.Screen]
    ) throws -> [CGRect] {
        let clock = Date(timeIntervalSince1970: 1_000_000)
        var memory = WindowActionMemory<Int>()
        var current = window
        var landed: [CGRect] = []
        for (command, keepsProportions) in steps {
            let host = try #require(WindowPlacementEngine.screen(containing: current, in: screens))
            let decision = memory.decide(
                key: 1, command: command, currentFrame: current, currentScreenID: host.id, cycleLength: 1,
                now: clock)
            let placement = try #require(
                WindowPlacementEngine.placement(
                    for: WindowPlacementEngine.Input(
                        command: command, windowFrame: current, screens: screens,
                        lastTileCommand: decision.lastTileCommand, keepsProportions: keepsProportions)))
            memory.commit(
                key: 1, command: command, tile: placement.tile, decision: decision,
                appliedFrame: placement.frame,
                screenID: placement.screenID, now: clock)
            current = placement.frame
            landed.append(placement.frame)
        }
        return landed
    }
}
