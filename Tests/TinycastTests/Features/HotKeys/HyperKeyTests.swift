import Foundation
import Testing

@testable import Tinycast

extension HotKeysSuite {
    @MainActor
    @Suite("Hyper Key")
    struct HyperKeyTests {
        nonisolated static let toF18 = HIDKeyMapping.capsLockToF18
        nonisolated static let toRightControl = HIDKeyMapping.capsLockToRightControl
        nonisolated static let otherTool = HIDKeyMapping(source: 0x7_0000_0029, destination: 0x7_0000_0035)
        nonisolated static let otherCapsLock = HIDKeyMapping(
            source: HIDKeyMapping.capsLock, destination: 0x7_0000_0029)

        // MARK: Key mappings

        struct Placement: Sendable, CustomTestStringConvertible {
            let testDescription: String
            let mapping: HIDKeyMapping
            let existing: [HIDKeyMapping]
            let expected: [HIDKeyMapping]
        }

        @Test(arguments: [
            Placement(
                testDescription: "an empty keyboard gets just ours", mapping: toF18, existing: [],
                expected: [toF18]),
            Placement(
                testDescription: "another tool's entry for a different key stays", mapping: toF18,
                existing: [otherTool], expected: [otherTool, toF18]),
            Placement(
                testDescription: "another entry for the same key is replaced", mapping: toF18,
                existing: [otherCapsLock, otherTool], expected: [otherTool, toF18]),
            Placement(
                testDescription: "switching routes swaps one Hyper entry for the other",
                mapping: toRightControl,
                existing: [toF18, otherTool], expected: [otherTool, toRightControl]),
            Placement(
                testDescription: "an entry already in place is left as it is", mapping: toF18,
                existing: [otherTool, toF18], expected: [otherTool, toF18])
        ])
        func placingReplacesOnlyTheSameKey(_ placement: Placement) {
            #expect(placement.mapping.replacingSource(in: placement.existing) == placement.expected)
        }

        @Test(arguments: [
            Placement(
                testDescription: "only the mapping still owned is removed", mapping: toF18,
                existing: [otherTool, toF18], expected: [otherTool]),
            Placement(
                testDescription: "another tool's replacement is left alone", mapping: toF18,
                existing: [otherCapsLock], expected: [otherCapsLock])
        ])
        func restoringRemovesOnlyOurMapping(_ placement: Placement) {
            #expect(placement.mapping.restoring([], in: placement.existing) == placement.expected)
        }

        @Test(arguments: zip([[toRightControl], [toF18], [otherTool]], [true, false, false]))
        func onlyTheSameKeySentElsewhereConflicts(_ existing: [HIDKeyMapping], _ conflicts: Bool) {
            #expect(Self.toF18.conflicts(with: existing) == conflicts)
        }

        @Test func userKeyMappingReadsNumbersAndIntegersAndSkipsMalformedEntries() {
            let raw: [Any] = [
                [
                    HIDKeyMapping.sourceKey: NSNumber(value: HIDKeyMapping.capsLock),
                    HIDKeyMapping.destinationKey: NSNumber(value: HIDKeyMapping.f18)
                ],
                [
                    HIDKeyMapping.sourceKey: Int(0x7_0000_0029),
                    HIDKeyMapping.destinationKey: Int(0x7_0000_0035)
                ],
                [HIDKeyMapping.sourceKey: NSNumber(value: HIDKeyMapping.capsLock)],
                "not a mapping"
            ]
            #expect(HIDKeyMapping.mappings(from: raw) == [Self.toF18, Self.otherTool])
        }

        @Test func aMissingUserKeyMappingReadsAsNoMappings() {
            #expect(HIDKeyMapping.mappings(from: nil).isEmpty)
        }

        @Test func aMappingSurvivesARoundTripThroughItsDictionary() {
            #expect(HIDKeyMapping(dictionary: Self.toRightControl.dictionary) == Self.toRightControl)
        }

        // MARK: Conflicts

        @Test(
            arguments: zip(
                [
                    "com.knollsoft.Hyperkey", "com.knollsoft.Superkey", "com.hegenberg.BetterTouchTool",
                    "com.raycast.macos",
                    "com.apple.Safari"
                ],
                [HyperKeyConflictPolicy.Severity.blocking, .blocking, .warning, .warning, nil]))
        func aKnownAppHasItsSeverity(_ bundleID: String, _ severity: HyperKeyConflictPolicy.Severity?) {
            #expect(HyperKeyConflictPolicy.severity(ofBundleID: bundleID) == severity)
        }

        @Test(
            arguments: zip(
                ["Karabiner DriverKit VirtualHIDKeyboard 1.8.0", "Apple Internal Keyboard"], [true, false]))
        func karabinersVirtualKeyboardIsRecognisedByName(_ name: String, _ isKarabiner: Bool) {
            #expect(HyperKeyConflictPolicy.isKarabinerVirtualKeyboard(named: name) == isKarabiner)
        }

        @Test func onePasswordIsALikelySecureInputHolder() {
            #expect(HyperKeyConflictPolicy.secureInputSuspects.contains("com.1password.1password"))
        }

        @Test func modifierKeysReportsEveryKeyboardWhoseCapsLockMoves() throws {
            let prefix = HyperKeyConflictPolicy.modifierMappingPrefix
            let preferences: [String: Any] = [
                prefix + "1452-834-0": [Self.toRightControl.dictionary],
                prefix + "1133-49948-0": [
                    HIDKeyMapping(source: HIDKeyMapping.capsLock, destination: HIDKeyMapping.capsLock)
                        .dictionary
                ],
                prefix + "0-0-0": [Self.toF18.dictionary],
                prefix + "1234-5-0": [Self.otherTool.dictionary],
                "AppleKeyboardUIMode": 2
            ]
            let remaps = HyperKeyConflictPolicy.capsLockRemaps(in: preferences)
            #expect(remaps == [.init(vendorID: 0, productID: 0), .init(vendorID: 1452, productID: 834)])
            #expect(try #require(remaps.first).isDefault)
        }

        @Test func noModifierKeysPreferencesMeansNoCapsLockConflicts() {
            #expect(HyperKeyConflictPolicy.capsLockRemaps(in: [:]).isEmpty)
        }

        struct KarabinerConfig: Sendable, CustomTestStringConvertible {
            let testDescription: String
            let key: String
            let json: String
            let remaps: Bool
        }

        private nonisolated static let simpleProfile = """
            {"selected": true, "simple_modifications": [{"from": {"key_code": "caps_lock"}, "to": [{"key_code": "escape"}]}]}
            """
        private nonisolated static let complexProfile = """
            {"selected": true, "complex_modifications": {"rules": [
                {"manipulators": [{"from": {"key_code": "right_command"}, "type": "basic"}]}
            ]}}
            """
        private nonisolated static let perDeviceProfile = """
            {"selected": true, "devices": [{"simple_modifications": [{"from": {"key_code": "left_option"}}]}]}
            """
        private nonisolated static let unselectedProfile = """
            {"selected": false, "simple_modifications": [{"from": {"key_code": "caps_lock"}}]}
            """

        @Test(arguments: [
            KarabinerConfig(
                testDescription: "a simple modification of the key", key: "capsLock",
                json: #"{"profiles": [\#(simpleProfile)]}"#, remaps: true),
            KarabinerConfig(
                testDescription: "a complex modification of the key", key: "rightCommand",
                json: #"{"profiles": [\#(complexProfile)]}"#, remaps: true),
            KarabinerConfig(
                testDescription: "a per-device modification of the key", key: "leftOption",
                json: #"{"profiles": [\#(perDeviceProfile)]}"#, remaps: true),
            KarabinerConfig(
                testDescription: "a profile that is not selected", key: "capsLock",
                json: #"{"profiles": [\#(unselectedProfile), \#(complexProfile)]}"#, remaps: false),
            KarabinerConfig(
                testDescription: "a modification of another key", key: "rightShift",
                json: #"{"profiles": [\#(simpleProfile)]}"#, remaps: false),
            KarabinerConfig(
                testDescription: "an unreadable config", key: "capsLock", json: "{", remaps: false)
        ])
        func karabinerConflictsOnlyWithASelectedRemapOfTheKey(_ config: KarabinerConfig) {
            #expect(
                HyperKeyConflictPolicy.karabinerRemaps(config.key, config: Data(config.json.utf8))
                    == config.remaps)
        }

        // MARK: One process per Hyper Key

        @Test func theLockPassesFromOneHolderToTheNext() throws {
            let scratch = try ScratchDirectory("hyper-key-lock")
            let url = scratch.url.appending(path: "hyper.lock")
            let first = RemapInstanceLock(url: url)
            let second = RemapInstanceLock(url: url)
            #expect(first.acquire())
            #expect(first.acquire(), "taking it again is a no-op")
            #expect(!second.acquire())
            #expect(second.holder() == getpid())
            first.release()
            #expect(second.acquire())
            #expect(!first.acquire())
        }

        @Test func aPathThroughARegularFileRefusesLockOwnership() throws {
            let scratch = try ScratchDirectory("hyper-key-lock")
            let existingLockFile = scratch.url.appending(path: "hyper.lock")
            try Data().write(to: existingLockFile)
            let lock = RemapInstanceLock(url: existingLockFile.appending(path: "missing/lock"))
            #expect(!lock.acquire())
            #expect(!lock.isHeld)
        }
    }
}
