import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Space Gesture")
    struct SpaceGestureTests {
        static let legacyProgress = Double(Float.leastNonzeroMagnitude)

        // MARK: Direction

        @Test func onlyTheTwoSpaceSwitchesAreDirections() {
            #expect(SpaceDirection(.nextSpace) == .next)
            #expect(SpaceDirection(.previousSpace) == .previous)
            #expect(SpaceDirection(.leftHalf) == nil, "a geometry command is not a direction")
            #expect(SpaceDirection(.toggleFullscreen) == nil)
            #expect(WindowCommand.ID.allCases.filter { SpaceDirection($0) != nil }.count == 2)
        }

        @Test func aDirectionReversesToTheOther() {
            #expect(SpaceDirection.next.reversed == .previous)
            #expect(SpaceDirection.previous.reversed == .next)
        }

        // MARK: Fixed point

        /// The floor is what keeps a deliberately tiny progress from quantizing away to a no-op.
        @Test(
            arguments: [
                (0, 0), (1, 65_536), (-1, -65_536), (0.5, 32_768), (1000, 65_536_000), (1e-9, 1), (-1e-9, -1),
                (legacyProgress, 1)
            ] as [(Double, Int32)])
        func aValueEncodesAsSixteenDotSixteen(_ value: Double, _ expected: Int32) {
            #expect(SpaceGesture.fixed1616(value) == expected)
        }

        // MARK: Fields

        @Test(arguments: [false, true], SpaceGesture.Phase.allCases)
        func everyPhaseIsAHorizontalDockSwipeWithEachFieldWrittenOnce(
            _ augmented: Bool, _ phase: SpaceGesture.Phase
        ) {
            let fields = Self.fields(phase, .next, augmented: augmented)
            #expect(Self.integer(fields, 55) == 30, "a DockControl event")
            #expect(Self.integer(fields, 110) == 23, "a dock-swipe HID type")
            #expect(Self.integer(fields, 132) == phase.rawValue)
            #expect(Self.integer(fields, 123) == 1, "horizontal motion")
            #expect(Set(fields.map(\.raw)).count == fields.count)
        }

        @Test func beganChangedAndEndedArePostedInOrder() {
            #expect(SpaceGesture.Phase.allCases.map(\.rawValue) == [1, 2, 4])
        }

        @Test(arguments: SpaceGesture.Phase.allCases)
        func theLegacyPathSignsTheSmallestProgressAndVelocityOnEveryPhase(_ phase: SpaceGesture.Phase) {
            let next = Self.fields(phase, .next, augmented: false)
            let previous = Self.fields(phase, .previous, augmented: false)
            #expect(Self.double(next, 124) == Self.legacyProgress)
            #expect(Self.double(previous, 124) == -Self.legacyProgress)
            #expect(Self.double(next, 129) == 1000)
            #expect(Self.double(next, 130) == 1000, "velocity on both axes")
            #expect(Self.double(previous, 129) == -1000)
            #expect(Self.value(next, 4205) == nil, "the payload is never an ordinary field")
        }

        @Test func theLegacyPathWritesNoPhaseAlias() {
            #expect(Self.fields(.began, .next, augmented: false).allSatisfy { $0.raw != 134 })
        }

        @Test(arguments: SpaceGesture.Phase.allCases)
        func theAugmentedPathCarriesTheMacOS27Fields(_ phase: SpaceGesture.Phase) throws {
            let next = Self.fields(phase, .next, augmented: true)
            let previous = Self.fields(phase, .previous, augmented: true)
            #expect(Self.integer(next, 134) == phase.rawValue, "the phase alias mirrors the phase")
            #expect(Self.double(next, 138) == 3, "the zoom delta the Dock expects")
            #expect(Self.double(next, 125) == 0.1, "the swipe starts at a nonzero position")
            #expect(Self.double(next, 169) == 12_345, "the process alias carries the timestamp")
            #expect(Self.value(next, 130) == nil, "no Y velocity")
            // Sign stays consistent with the legacy path; inverting it moves the wrong way.
            let progress = try #require(Self.double(next, 124))
            #expect(progress > 0)
            #expect(try #require(Self.double(previous, 124)) < 0)
            #expect(SpaceGesture.fixed1616(progress) == 1, "progress survives quantization as one step")
        }

        /// Velocity before the last phase would bounce the Space back.
        @Test func onlyTheAugmentedEndedPhaseFlings() {
            #expect(Self.value(Self.fields(.began, .next, augmented: true), 129) == nil)
            #expect(Self.value(Self.fields(.changed, .next, augmented: true), 129) == nil)
            #expect(Self.double(Self.fields(.ended, .next, augmented: true), 129) == 1000)
            #expect(Self.double(Self.fields(.ended, .previous, augmented: true), 129) == -1000)
        }

        // MARK: Payload

        @Test(arguments: [SpaceGesture.Phase.began, .changed])
        func anEarlyPayloadIsAHeaderAndOneFluidRecord(_ phase: SpaceGesture.Phase) {
            let payload = SpaceGesture.payload(phase: phase, direction: .next, timestamp: 7)
            #expect(payload.count == 68)
            #expect(Self.read(payload, at: 24, as: UInt32.self) == 1, "one event")
        }

        @Test func theEndedPayloadAppendsAVelocityRecord() {
            let payload = SpaceGesture.payload(phase: .ended, direction: .next, timestamp: 7)
            #expect(payload.count == 96)
            #expect(Self.read(payload, at: 24, as: UInt32.self) == 2, "two events")
        }

        @Test func thePayloadHeaderCarriesTheTimestampAndNothingElse() {
            let payload = SpaceGesture.payload(phase: .ended, direction: .next, timestamp: 99)
            #expect(Self.read(payload, at: 0, as: UInt64.self) == 99)
            #expect(Self.read(payload, at: 8, as: UInt64.self) == 0, "the sender id is unset")
            #expect(Self.read(payload, at: 20, as: UInt32.self) == 0, "no trailing attributes")
        }

        @Test func theFluidRecordIsAHorizontalSingleStepTouchGesture() {
            let payload = SpaceGesture.payload(phase: .ended, direction: .next, timestamp: 99)
            #expect(Self.read(payload, at: 28, as: UInt32.self) == 40, "its declared size")
            #expect(Self.read(payload, at: 32, as: UInt32.self) == 23, "a touch gesture")
            #expect(
                Self.read(payload, at: 36, as: UInt32.self) == UInt32(SpaceGesture.Phase.ended.rawValue)
                    << 24,
                "the phase rides in the top byte of the options")
            #expect(Self.read(payload, at: 40, as: UInt8.self) == 0, "depth zero")
            #expect(Self.read(payload, at: 44, as: Int32.self) == 6_553, "the start position 0.1 in 16.16")
            #expect(Self.read(payload, at: 56, as: UInt32.self) == 0, "no swipe mask")
            #expect(Self.read(payload, at: 60, as: UInt16.self) == 1, "horizontal motion")
            #expect(Self.read(payload, at: 62, as: UInt16.self) == 3, "the primary dock-swipe flavour")
            #expect(Self.read(payload, at: 64, as: Int32.self) == 1, "progress lands on one step")
        }

        @Test func theVelocityRecordFlingsHorizontallyInSixteenDotSixteen() {
            let payload = SpaceGesture.payload(phase: .ended, direction: .next, timestamp: 99)
            #expect(Self.read(payload, at: 68, as: UInt32.self) == 28, "its declared size")
            #expect(Self.read(payload, at: 72, as: UInt32.self) == 9, "a velocity")
            #expect(Self.read(payload, at: 80, as: UInt8.self) == 1, "depth one")
            #expect(Self.read(payload, at: 84, as: Int32.self) == 1000 * 65_536)
            #expect(Self.read(payload, at: 88, as: Int32.self) == 0, "no vertical component")
        }

        @Test func previousReversesProgressAndTheFling() {
            let payload = SpaceGesture.payload(phase: .ended, direction: .previous, timestamp: 99)
            #expect(Self.read(payload, at: 64, as: Int32.self) == -1)
            #expect(Self.read(payload, at: 84, as: Int32.self) == -1000 * 65_536)
        }

        /// The blob is framed big-endian against field 4205.
        @Test(arguments: [(68, [0, 68, 0x10, 0x6D]), (96, [0, 96, 0x10, 0x6D]), (300, [1, 44, 0x10, 0x6D])])
        func theRecordHeaderFramesThePayloadSize(_ count: Int, _ expected: [UInt8]) {
            #expect(SpaceGesture.payloadRecordHeader(payloadCount: count) == expected)
        }

        @Test func onlyVersionTwoIsSplicedIntoTheRawIOHIDField() {
            #expect(SpaceGesture.payloadField == 4205)
            #expect(SpaceGesture.dataVersion == [0, 0, 0, 2])
        }

        // MARK: Reading results

        private static func fields(
            _ phase: SpaceGesture.Phase, _ direction: SpaceDirection, augmented: Bool
        ) -> [SpaceGesture.Field] {
            SpaceGesture.fields(phase: phase, direction: direction, augmented: augmented, timestamp: 12_345)
        }

        private static func value(_ fields: [SpaceGesture.Field], _ raw: UInt32) -> SpaceGesture.FieldValue? {
            fields.first { $0.raw == raw }?.value
        }

        private static func double(_ fields: [SpaceGesture.Field], _ raw: UInt32) -> Double? {
            guard case .double(let value) = value(fields, raw) else { return nil }
            return value
        }

        private static func integer(_ fields: [SpaceGesture.Field], _ raw: UInt32) -> Int64? {
            guard case .integer(let value) = value(fields, raw) else { return nil }
            return value
        }

        /// The payload is packed little-endian, so every read mirrors how the WindowServer parses it.
        private static func read<T: FixedWidthInteger>(_ data: Data, at offset: Int, as type: T.Type) -> T {
            let start = data.startIndex + offset
            return data[start..<start + MemoryLayout<T>.size].reversed().reduce(T(0)) { $0 << 8 | T($1) }
        }
    }
}
