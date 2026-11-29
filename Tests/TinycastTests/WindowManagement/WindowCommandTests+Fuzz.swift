import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowCommandTests {
    static let fuzzDisplays: [[WindowPlacementEngine.Screen]] = [
        [mainScreen],
        [
            mainScreen,
            screen(
                2, CGRect(x: 1440, y: -200, width: 2560, height: 1440),
                visible: CGRect(x: 1440, y: -175, width: 2560, height: 1390))
        ],
        [
            screen(
                5, CGRect(x: 0, y: 0, width: 1024, height: 640),
                visible: CGRect(x: 0, y: 25, width: 1024, height: 590)),
            screen(
                6, CGRect(x: -3840, y: 0, width: 3840, height: 2160),
                visible: CGRect(x: -3840, y: 25, width: 3840, height: 2060))
        ]
    ]
    static let fuzzWindows: [CGRect] = [
        CGRect(x: 100, y: 100, width: 600, height: 400), .zero,
        CGRect(x: -900, y: -900, width: 200, height: 150),
        CGRect(x: 200, y: 200, width: 5000, height: 4000), CGRect(x: 1439, y: 899, width: 1, height: 1)
    ]
    static let fuzzGaps: [CGFloat] = [0, 1, 8, 25, 200]
    static let fuzzSteps = [0, 1, 5, -3]
    /// A cycle, a step or a display move exists to move the window, so repeating one is no no-op.
    static let movesOnRepeat: Set<WindowCommand.ID> = [
        .makeLarger, .makeSmaller, .moveLeft, .moveRight, .moveUp, .moveDown, .nextDisplay, .previousDisplay
    ]

    /// Every input the sweep covers for one command on one set of displays.
    static func fuzzInputs(
        _ command: WindowCommand.ID, on screens: [WindowPlacementEngine.Screen]
    ) -> [WindowPlacementEngine.Input] {
        fuzzWindows.flatMap { window in
            fuzzGaps.flatMap { gap in
                WindowCycle.allCases.flatMap { cycle in
                    fuzzSteps.map { step in
                        WindowPlacementEngine.Input(
                            command: command, windowFrame: window, screens: screens, gap: gap, step: step,
                            cycle: cycle, restoreFrame: window)
                    }
                }
            }
        }
    }

    @Test func theSweepExercisesAMeaningfulNumberOfPlacements() {
        let placed = Self.fuzzDisplays.flatMap { screens in
            WindowCommand.ID.allCases.flatMap { Self.fuzzInputs($0, on: screens) }
        }.compactMap(WindowPlacementEngine.placement(for:))
        #expect(placed.count > 1000)
    }

    /// A nil placement is a legitimate quiet no-op; any placement made must be sound.
    @Test(arguments: fuzzDisplays.indices, WindowCommand.ID.allCases)
    func everyPlacementIsFiniteOnItsDisplayAndDeterministic(_ displays: Int, _ command: WindowCommand.ID) {
        let screens = Self.fuzzDisplays[displays]
        for input in Self.fuzzInputs(command, on: screens) {
            guard let placement = WindowPlacementEngine.placement(for: input) else { continue }
            let frame = placement.frame
            let label = "gap \(input.gap) step \(input.step) \(input.cycle) window \(input.windowFrame)"
            #expect(
                frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite && frame.height.isFinite,
                "non-finite: \(label)")
            #expect(frame.width >= 0 && frame.height >= 0, "negative size: \(label)")
            let host = screens.first { $0.id == placement.screenID }
            #expect(host != nil, "unknown screen: \(label)")
            if let host { #expect(!frame.intersection(host.visibleFrame).isNull, "off-screen: \(label)") }
            #expect(
                WindowPlacementEngine.placement(for: input)?.frame == frame, "non-deterministic: \(label)")
        }
    }

    /// Only step 0 is idempotent: a cycle exists to move the window.
    @Test(arguments: fuzzDisplays.indices, WindowCommand.ID.allCases.filter { !movesOnRepeat.contains($0) })
    func aRepeatAtStepZeroDoesNotDrift(_ displays: Int, _ command: WindowCommand.ID) {
        for input in Self.fuzzInputs(command, on: Self.fuzzDisplays[displays]) where input.step == 0 {
            guard let frame = WindowPlacementEngine.placement(for: input)?.frame else { continue }
            var repeated = input
            repeated.windowFrame = frame
            guard let again = WindowPlacementEngine.placement(for: repeated)?.frame else { continue }
            #expect(again == frame, "gap \(input.gap) \(input.cycle) window \(input.windowFrame)")
        }
    }
}
