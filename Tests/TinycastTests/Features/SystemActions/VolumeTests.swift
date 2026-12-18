import Foundation
import Testing

@testable import Tinycast

extension SystemActionsSuite {
    @Suite("Volume")
    struct VolumeTests {
        static let locale = Locale(identifier: "en_US")
        static let tolerance = 1e-9
        private static let step = 0.05

        @Test func theGridIsTwentyStepsOfFivePercent() {
            #expect(VolumeLevel.steps == 20)
            #expect((VolumeLevel.stepped(0, up: true) - Self.step).magnitude < Self.tolerance)
        }

        @Test(arguments: [(-0.5, 0.0), (1.5, 1), (0.42, 0.42)])
        func clampingKeepsALevelInRange(_ level: Double, _ expected: Double) {
            #expect((VolumeLevel.clamped(level) - expected).magnitude < Self.tolerance)
        }

        @Test(arguments: [("50", 0.5), (" 25% ", 0.25), ("0", 0)])
        func aLinkPercentReadsAsALevel(_ text: String, _ expected: Double) {
            #expect(VolumeLevel.level(fromPercent: text) == expected)
        }

        @Test(arguments: ["101", "-1", "loud", "", "nan", "50%%"])
        func aMalformedOrOutOfRangePercentIsNoLevel(_ text: String) {
            #expect(VolumeLevel.level(fromPercent: text) == nil)
        }

        @Test(arguments: 0..<VolumeLevel.steps)
        func upFromAGridLineMovesOneStep(_ line: Int) {
            let level = Double(line) * Self.step
            #expect(
                (VolumeLevel.stepped(level, up: true) - (level + Self.step)).magnitude < Self.tolerance)
        }

        @Test(arguments: 1...VolumeLevel.steps)
        func downFromAGridLineMovesOneStep(_ line: Int) {
            let level = Double(line) * Self.step
            #expect(
                (VolumeLevel.stepped(level, up: false) - (level - Self.step)).magnitude < Self.tolerance)
        }

        /// Off-grid levels move one line from their nearest line; the ends absorb further presses.
        @Test(arguments: [
            (0.37, true, 0.40), (0.37, false, 0.30), (0.01, false, 0), (0.99, true, 1), (0.021, true, 0.05),
            (0, false, 0), (1, true, 1), (-1, false, 0), (2, true, 1)
        ])
        func aPressLandsOnTheGrid(_ level: Double, _ up: Bool, _ expected: Double) {
            #expect((VolumeLevel.stepped(level, up: up) - expected).magnitude < Self.tolerance)
        }

        @Test(arguments: [(true, [0.40, 0.45, 0.50, 0.55]), (false, [0.30, 0.25, 0.20, 0.15])])
        func repeatedPressesFromOffTheGridStayOnIt(_ up: Bool, _ expected: [Double]) {
            var level = 0.37
            for want in expected {
                level = VolumeLevel.stepped(level, up: up)
                #expect((level - want).magnitude < Self.tolerance)
            }
        }

        @Test(arguments: [(false, 0.01, 0.0), (true, -0.01, 1)])
        func aDeviceReadingOffTheLineStillReachesTheEnd(_ up: Bool, _ drift: Double, _ end: Double) {
            var stored = 0.5
            var target = stored
            for _ in 0..<10 {
                target = VolumeLevel.stepped(stored, up: up)
                stored = target + drift
            }
            #expect((target - end).magnitude < Self.tolerance)
        }

        /// The preset commands sit on the grid, so a step after one of them is still round.
        @Test(arguments: [0, 0.25, 0.5, 0.75, 1.0])
        func aPresetSitsOnTheGrid(_ preset: Double) {
            let line = preset * Double(VolumeLevel.steps)
            #expect(line == line.rounded())
        }

        @Test(arguments: [
            (0.8, true, "speaker.slash.fill"), (0, false, "speaker.slash.fill"),
            (0.05, false, "speaker.wave.1.fill"), (0.5, false, "speaker.wave.2.fill"),
            (1, false, "speaker.wave.2.fill")
        ])
        func theSpeakerGlyphFollowsTheLevel(_ level: Double, _ muted: Bool, _ expected: String) {
            #expect(VolumeLevel.symbol(level: level, muted: muted) == expected)
        }

        @Test func anOutOfRangeLevelClampsBeforePickingAGlyph() {
            #expect(VolumeLevel.symbol(level: 2) == VolumeLevel.symbol(level: 1))
        }

        @Test func theGlyphBandsOnlyClimbAndAreAllReachableOnTheGrid() {
            let bands = stride(from: 0.0, through: 1.0, by: Self.step).map {
                VolumeLevel.symbol(level: $0)
            }
            #expect(
                zip(bands, bands.dropFirst()).allSatisfy { $0 <= $1 }, "a rising level never draws quieter")
            #expect(Set(bands).count == 3)
        }

        @Test(arguments: [(0, "0%"), (0.45, "45%"), (1, "100%"), (1.4, "100%"), (-0.2, "0%")])
        func aLevelReadsAsAWholePercent(_ level: Double, _ expected: String) {
            #expect(VolumeLevel.percentage(level, locale: Self.locale) == expected)
        }

        @Test func theSuppliedLocaleControlsPercentSpacing() {
            #expect(VolumeLevel.percentage(0.45, locale: Locale(identifier: "fr_FR")) == "45\u{00a0}%")
        }

        @Test(arguments: 0...VolumeLevel.steps)
        func noGridLevelReadsAsAFraction(_ line: Int) {
            #expect(!VolumeLevel.percentage(Double(line) * Self.step, locale: Self.locale).contains("."))
        }
    }
}
