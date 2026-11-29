import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowCommandTests {
    typealias Memory = WindowActionMemory<Int>

    static let clock = Date(timeIntervalSince1970: 1_000_000)
    static let half = CGRect(x: 0, y: 0, width: 720, height: 900)
    static let fullScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    // MARK: The cycle

    @Test func aFirstPressStartsAFreshChainOnItsOwnDisplay() {
        let decision = Self.decide(Memory(), .leftHalf, Self.window)
        #expect(decision.step == 0)
        #expect(!decision.canRestore, "a never-seen window has nothing to restore to")
        #expect(decision.restoreFrame == Self.window, "the first press captures the original frame")
        #expect(decision.originScreenID == 1)
    }

    @Test func repeatsAdvanceTheCycleAndNeverDisturbTheRestorePoint() throws {
        var memory = Self.seeded()
        for expected in [1, 2, 0, 1] {
            let current = try #require(memory.record(for: 1)).appliedFrame
            let decision = Self.decide(memory, .leftHalf, current)
            #expect(decision.step == expected)
            #expect(decision.restoreFrame == Self.window, "at step \(expected)")
            #expect(decision.canRestore)
            memory.commit(
                key: 1, command: .leftHalf, decision: decision,
                appliedFrame: try #require(Self.frame(.leftHalf)),
                screenID: 1, now: Self.clock)
        }
    }

    @Test func aDifferentCommandRestartsTheCycleButKeepsTheRestorePoint() {
        let decision = Self.decide(Self.seeded(), .rightHalf, Self.half)
        #expect(decision.step == 0)
        #expect(decision.restoreFrame == Self.window)
    }

    @Test func aDifferentDisplayRestartsTheChainThere() {
        let decision = Self.decide(Self.seeded(), .leftHalf, Self.half, screen: 2)
        #expect(decision.step == 0)
        #expect(decision.originScreenID == 2)
    }

    @Test func anotherWindowHasItsOwnChain() {
        let decision = Self.seeded().decide(
            key: 99, command: .leftHalf, currentFrame: Self.window, currentScreenID: 1, cycleLength: 3,
            now: Self.clock)
        #expect(decision.step == 0)
        #expect(!decision.canRestore)
    }

    /// A chain the display cycle carried elsewhere keeps counting from where it started.
    @Test func aChainContinuesOnTheDisplayItLandedOn() {
        var memory = Memory()
        let seed = Self.decide(memory, .leftHalf, Self.window, cycleLength: 4)
        memory.commit(
            key: 1, command: .leftHalf, decision: seed, appliedFrame: Self.half, screenID: 2, now: Self.clock)
        let decision = Self.decide(memory, .leftHalf, Self.half, screen: 2, cycleLength: 4)
        #expect(decision.step == 1)
        #expect(decision.originScreenID == 1)
    }

    @Test func aUserDragRestartsTheCycleAndReAnchorsTheRestorePoint() {
        let dragged = CGRect(x: 400, y: 400, width: 500, height: 300)
        let decision = Self.decide(Self.seeded(tile: .leftHalf), .leftHalf, dragged)
        #expect(decision.step == 0)
        #expect(decision.restoreFrame == dragged)
        #expect(decision.lastTileCommand == nil, "a drag forgets the remembered tile")
    }

    /// A quantising app that lands a point off its target must not read as a user drag.
    @Test func aSubToleranceDifferenceKeepsTheCycleRunning() {
        let quantised = CGRect(
            x: Self.half.minX + 1, y: Self.half.minY, width: Self.half.width - 1, height: 900)
        let decision = Self.decide(Self.seeded(tile: .leftHalf), .leftHalf, quantised)
        #expect(decision.step == 1)
        #expect(decision.lastTileCommand == .leftHalf)
    }

    @Test func cyclingOffPinsEveryRepeatToStepZero() {
        var memory = Memory()
        var decision = Self.decide(memory, .leftHalf, Self.window, cycleLength: 1)
        for _ in 0..<5 {
            memory.commit(
                key: 1, command: .leftHalf, decision: decision, appliedFrame: Self.half, screenID: 1,
                now: Self.clock)
            decision = Self.decide(memory, .leftHalf, Self.half, cycleLength: 1)
            #expect(decision.step == 0)
        }
    }

    @Test func aNonCyclingCommandNeverAdvancesWithCyclingOn() {
        let length = Self.length(.maximize, .sizes, [Self.mainScreen])
        var memory = Memory()
        var decision = Self.decide(memory, .maximize, Self.window, cycleLength: length)
        for _ in 0..<5 {
            memory.commit(
                key: 1, command: .maximize, decision: decision, appliedFrame: Self.fullScreen, screenID: 1,
                now: Self.clock)
            decision = Self.decide(memory, .maximize, Self.fullScreen, cycleLength: length)
            #expect(decision.step == 0)
        }
    }

    @Test(arguments: [(30.0, 1), (120, 0)])
    func aCycleRestartsOnlyPastItsTimeout(_ elapsed: TimeInterval, _ step: Int) {
        var memory = Memory(cycleTimeout: 60)
        let seed = Self.decide(memory, .leftHalf, Self.window)
        memory.commit(
            key: 1, command: .leftHalf, decision: seed, appliedFrame: Self.half, screenID: 1, now: Self.clock)
        let decision = memory.decide(
            key: 1, command: .leftHalf, currentFrame: Self.half, currentScreenID: 1, cycleLength: 3,
            now: Self.clock.addingTimeInterval(elapsed))
        #expect(decision.step == step)
    }

    // MARK: Restore

    @Test func theRestorePointSurvivesARunOfCommandsAndRestoreIsIdempotent() throws {
        let run = try Self.afterARun()
        var memory = run.memory
        let applied = run.applied
        let decision = Self.decide(memory, .restore, applied)
        #expect(decision.restoreFrame == Self.window)
        #expect(decision.canRestore)
        let restored = try #require(Self.frame(.restore, restore: decision.restoreFrame))
        #expect(restored == Self.window, "restore returns the true original frame")
        memory.commit(
            key: 1, command: .restore, decision: decision, appliedFrame: restored, screenID: 1,
            now: Self.clock)
        let second = Self.decide(memory, .restore, restored)
        #expect(Self.frame(.restore, restore: second.restoreFrame) == Self.window)
    }

    /// Fullscreen breaks the cycle chain but keeps the restore point.
    @Test func forgettingTheCycleRestartsTheChainAndKeepsTheRestorePoint() throws {
        let run = try Self.afterARun()
        var memory = run.memory
        let applied = run.applied
        let decision = Self.decide(memory, .restore, applied)
        memory.commit(
            key: 1, command: .restore, decision: decision, appliedFrame: Self.window, screenID: 1,
            now: Self.clock)
        memory.forgetCycle(key: 1, isFullScreen: true)
        let record = try #require(memory.record(for: 1))
        #expect(record.step == 0)
        #expect(record.originScreenID == record.screenID, "the chain restarts on the current display")
        #expect(record.restoreFrame == Self.window)
        let toggledIn = Self.decide(memory, .restore, Self.fullScreen, cycleLength: 1, isFullScreen: true)
        #expect(toggledIn.canRestore)
        #expect(!toggledIn.restoresFullScreen, "a window our toggle fullscreened restores to its frame")
        #expect(toggledIn.restoreFrame == Self.window)
    }

    @Test func aChainThatStartsFullscreenRestoresBackIntoFullscreen() {
        var memory = Memory()
        let leaving = Self.decide(memory, .leftHalf, Self.fullScreen, isFullScreen: true)
        #expect(leaving.step == 0, "a press on a fullscreen window starts its cycle at ½")
        #expect(leaving.restoresFullScreen)
        memory.commit(
            key: 1, command: .leftHalf, decision: leaving, appliedFrame: Self.half, screenID: 1,
            now: Self.clock)
        let back = Self.decide(memory, .restore, Self.half, cycleLength: 1)
        #expect(back.canRestore && back.restoresFullScreen)
        memory.commit(
            key: 1, command: .restore, decision: back, appliedFrame: Self.half, screenID: 1, now: Self.clock,
            appliedFullScreen: true)
        let again = Self.decide(memory, .restore, Self.fullScreen, cycleLength: 1, isFullScreen: true)
        #expect(
            again.canRestore && again.restoresFullScreen, "a window Restore fullscreened is the same chain")
    }

    @Test func afterAFullscreenDisplayMoveRestoreTargetsTheFullscreenItIsIn() {
        var memory = Memory()
        let move = Self.decide(memory, .nextDisplay, Self.fullScreen, cycleLength: 1, isFullScreen: true)
        memory.commit(
            key: 1, command: .nextDisplay, decision: move, appliedFrame: Self.window, screenID: 2,
            now: Self.clock,
            appliedFullScreen: true)
        let afterMove = Self.decide(
            memory, .restore, CGRect(x: 1440, y: 0, width: 2560, height: 1440), screen: 2, cycleLength: 1,
            isFullScreen: true)
        #expect(afterMove.canRestore && afterMove.restoresFullScreen)
        let exitedByHand = Self.decide(memory, .restore, Self.window, screen: 2, cycleLength: 1)
        #expect(
            exitedByHand.restoresFullScreen, "leaving our fullscreen for the frame we placed keeps the chain")
    }

    @Test func fullscreenEnteredOutsideTinycastStartsANewChainThere() {
        var memory = Memory()
        let seed = Self.decide(memory, .leftHalf, Self.window, cycleLength: 1)
        #expect(!seed.restoresFullScreen, "a windowed chain restores to a frame")
        memory.commit(
            key: 1, command: .leftHalf, decision: seed, appliedFrame: Self.half, screenID: 1, now: Self.clock)
        let external = Self.decide(memory, .restore, Self.fullScreen, cycleLength: 1, isFullScreen: true)
        #expect(external.restoresFullScreen)
        #expect(external.lastTileCommand == nil)
        #expect(external.restoreFrame == Self.fullScreen, "the restore point is refreshed")
    }

    // MARK: Capacity

    @Test func theMemoryKeepsOnlyItsMostRecentlyUsedWindows() {
        let memory = Self.filled()
        #expect(memory.count == 64)
        #expect(memory.record(for: 99) != nil)
        #expect(memory.record(for: 36) != nil, "the 64 most recent keys survive")
        #expect(memory.record(for: 0) == nil, "the oldest key is evicted")
    }

    @Test func forgettingDropsOnlyTheNamedWindows() {
        var memory = Self.filled()
        memory.forget { $0 % 2 == 0 }
        #expect(memory.record(for: 99) != nil)
        #expect(memory.record(for: 98) == nil)
        memory.forget(key: 99)
        #expect(memory.record(for: 99) == nil)
    }

    // MARK: Building memories

    static func decide(
        _ memory: Memory, _ command: WindowCommand.ID, _ frame: CGRect, screen: Int = 1, cycleLength: Int = 3,
        isFullScreen: Bool = false
    ) -> Memory.Decision {
        memory.decide(
            key: 1, command: command, currentFrame: frame, currentScreenID: screen, cycleLength: cycleLength,
            now: clock, isFullScreen: isFullScreen)
    }

    /// One Left Half press on `window`, committed as landing on the left half.
    static func seeded(tile: WindowCommand.ID? = nil) -> Memory {
        var memory = Memory()
        let decision = decide(memory, .leftHalf, window)
        memory.commit(
            key: 1, command: .leftHalf, tile: tile, decision: decision, appliedFrame: half, screenID: 1,
            now: clock)
        return memory
    }

    /// Left Half, then Maximize, Top Right Quarter and Center Third, each landing where it places.
    static func afterARun() throws -> (memory: Memory, applied: CGRect) {
        var memory = seeded()
        var applied = half
        for command in [WindowCommand.ID.maximize, .topRightQuarter, .centerThird] {
            let decision = decide(memory, command, applied)
            applied = try #require(frame(command))
            memory.commit(
                key: 1, command: command, decision: decision, appliedFrame: applied, screenID: 1, now: clock)
        }
        return (memory, applied)
    }

    /// A memory of capacity 64 after 100 windows each took one press, in key order.
    static func filled() -> Memory {
        var memory = Memory(capacity: 64)
        for key in 0..<100 {
            let decision = memory.decide(
                key: key, command: .leftHalf, currentFrame: window, currentScreenID: 1, cycleLength: 3,
                now: clock)
            memory.commit(
                key: key, command: .leftHalf, decision: decision, appliedFrame: half, screenID: 1, now: clock)
        }
        return memory
    }
}
