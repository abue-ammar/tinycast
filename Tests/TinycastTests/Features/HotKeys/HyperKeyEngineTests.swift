import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension HotKeysSuite {
    @Suite("Hyper Key Engine")
    struct HyperKeyEngineTests {
        private static let shift = CGEventFlags.maskShift.rawValue
        private static let command = CGEventFlags.maskCommand.rawValue
        private static let option = CGEventFlags.maskAlternate.rawValue
        private static let releasedChord = HyperKeyEngine.Decision.rewrite(
            flags: 0, keyCode: Int64(kVK_Command), asFlagsChanged: true)

        private static func route(
            _ key: HyperKeyPhysicalKey, secureInputCompatible: Bool = false
        ) throws
            -> HyperKeyRoute
        {
            try #require(key.route(secureInputCompatible: secureInputCompatible))
        }

        // MARK: The chord

        struct Chord: Sendable, CustomTestStringConvertible {
            let route: HyperKeyRoute
            let includesShift: Bool

            static let all = HyperKeyPhysicalKey.allCases.filter { $0 != .none }.flatMap { key in
                [false, true].flatMap { includesShift in
                    [false, true].compactMap { compatible in
                        key.route(secureInputCompatible: compatible).map {
                            Chord(route: $0, includesShift: includesShift)
                        }
                    }
                }
            }

            var held: UInt64 { route.modifier?.deviceMask ?? 0 }
            var isF18: Bool { route.modifier == nil }

            func pressed() -> (HyperKeyEngine, HyperKeyEngine.Result) {
                var engine = HyperKeyEngine(route: route, includesShift: includesShift)
                let result = engine.handle(
                    type: isF18 ? .keyDown : .flagsChanged, keyCode: route.tapKeyCode,
                    flags: isF18 ? CGEventFlags.maskSecondaryFn.rawValue : held, at: 0)
                return (engine, result)
            }

            var testDescription: String {
                "\(route.key) via \(route.tapKeyCode), Include Shift \(includesShift)"
            }
        }

        @Test(arguments: Chord.all)
        func pressingEmitsTheChordAsCommandTransitions(_ chord: Chord) throws {
            let decision = chord.pressed().1.decision
            let flags = try #require(decision.rewrittenFlags)
            let expected =
                CGEventFlags([.maskCommand, .maskControl, .maskAlternate]).rawValue
                | (chord.includesShift ? Self.shift : 0)
            #expect(flags & 0x1F0000 == expected)
            #expect(decision == .rewrite(flags: flags, keyCode: Int64(kVK_Command), asFlagsChanged: true))
            #expect(flags & 0x810000 == 0, "Caps Lock and Fn residue is stripped")
        }

        @Test(
            arguments: Chord.all.filter {
                [.rightControl, .rightOption, .rightShift, .rightCommand].contains($0.route.modifier)
            })
        func aRightModifierStripsItsOwnDeviceBit(_ chord: Chord) throws {
            let flags = try #require(chord.pressed().1.decision.rewrittenFlags)
            #expect(flags & chord.held == 0)
        }

        @Test(arguments: Chord.all)
        func theHeldChordAppliesToKeys(_ chord: Chord) throws {
            var (engine, _) = chord.pressed()
            let combo = engine.handle(type: .keyDown, keyCode: kVK_ANSI_G, flags: chord.held, at: 0.05)
            let flags = try #require(combo.decision.rewrittenFlags)
            #expect(flags & Self.command != 0)
        }

        @Test(arguments: Chord.all)
        func releasingAfterAComboClearsTheChordWithoutAQuickPress(_ chord: Chord) {
            var (engine, _) = chord.pressed()
            _ = engine.handle(type: .keyDown, keyCode: kVK_ANSI_G, flags: chord.held, at: 0.05)
            let up = engine.handle(
                type: chord.isF18 ? .keyUp : .flagsChanged, keyCode: chord.route.tapKeyCode, flags: 0, at: 0.1
            )
            #expect(up.effect == nil)
            #expect(up.decision == Self.releasedChord)
            #expect(!engine.isActive)
            #expect(engine.handle(type: .keyDown, keyCode: kVK_ANSI_G, flags: 0, at: 0.2).decision == .pass)
        }

        // MARK: Modifier Hyper keys

        private static let rightCommand: UInt64 = 0x10

        @Test func aKeyCarryingTheDeviceBitIsAChordWithoutASeenPress() throws {
            var engine = HyperKeyEngine(route: try Self.route(.rightCommand))
            let key = engine.handle(
                type: .keyDown, keyCode: kVK_ANSI_G, flags: Self.command | Self.rightCommand, at: 0)
            #expect(key.decision != .pass)
        }

        @Test func theOtherCommandKeepsTheChordWithoutTheHyperKeysBit() throws {
            var engine = HyperKeyEngine(route: try Self.route(.rightCommand))
            _ = engine.handle(
                type: .flagsChanged, keyCode: kVK_RightCommand, flags: Self.command | Self.rightCommand, at: 1
            )
            let left = engine.handle(
                type: .flagsChanged, keyCode: kVK_Command, flags: Self.command | 0x8 | Self.rightCommand,
                at: 1.1)
            let flags = try #require(left.decision.rewrittenFlags)
            #expect(flags & Self.rightCommand == 0)
        }

        @Test func aKeyWithoutTheDeviceBitEndsAMissedRelease() throws {
            var engine = HyperKeyEngine(route: try Self.route(.rightCommand))
            _ = engine.handle(
                type: .flagsChanged, keyCode: kVK_RightCommand, flags: Self.command | Self.rightCommand, at: 1
            )
            _ = engine.handle(
                type: .flagsChanged, keyCode: kVK_Command, flags: Self.command | 0x8 | Self.rightCommand,
                at: 1.1)
            #expect(engine.handle(type: .keyDown, keyCode: kVK_ANSI_G, flags: 0, at: 2).decision == .pass)
            #expect(!engine.isActive)
        }

        @Test func releaseKeepsAModifierThatIsStillHeld() throws {
            var engine = HyperKeyEngine(route: try Self.route(.rightCommand))
            _ = engine.handle(
                type: .flagsChanged, keyCode: kVK_RightCommand, flags: Self.command | Self.rightCommand, at: 3
            )
            let release = engine.handle(
                type: .flagsChanged, keyCode: kVK_RightCommand, flags: Self.option | 0x20, at: 3.1)
            #expect(
                release.decision
                    == .rewrite(flags: Self.option | 0x20, keyCode: Int64(kVK_Command), asFlagsChanged: true))
        }

        private static let leftShift: UInt64 = 0x2
        private static let rightShift: UInt64 = 0x4

        private static func shiftHyperKey() throws -> HyperKeyEngine {
            var engine = HyperKeyEngine(route: try route(.leftShift), includesShift: false)
            _ = engine.handle(type: .flagsChanged, keyCode: kVK_Shift, flags: shift | leftShift, at: 0)
            return engine
        }

        @Test func aShiftHyperKeyWithoutIncludeShiftDropsShift() throws {
            var engine = try Self.shiftHyperKey()
            let key = engine.handle(
                type: .keyDown, keyCode: kVK_ANSI_K, flags: Self.shift | Self.leftShift, at: 0.1)
            let flags = try #require(key.decision.rewrittenFlags)
            #expect(flags & (Self.shift | Self.leftShift) == 0)
        }

        @Test func theOtherShiftKeepsShiftButNotTheHyperKeysBit() throws {
            var engine = try Self.shiftHyperKey()
            let key = engine.handle(
                type: .keyDown, keyCode: kVK_ANSI_K, flags: Self.shift | Self.leftShift | Self.rightShift,
                at: 0.2
            )
            let flags = try #require(key.decision.rewrittenFlags)
            #expect(flags & Self.shift != 0)
            #expect(flags & Self.rightShift != 0)
            #expect(flags & Self.leftShift == 0)
        }

        // MARK: Unused presses

        @Test(arguments: [0.01, 0.1, 0.8])
        func anUnusedPressReportsHowLongItWasHeld(_ duration: TimeInterval) throws {
            let route = try Self.route(.capsLock)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .keyDown, keyCode: route.tapKeyCode, flags: 0, at: 0)
            let up = engine.handle(type: .keyUp, keyCode: route.tapKeyCode, flags: 0, at: duration)
            #expect(up.effect == .unusedPress(heldFor: duration))
        }

        @Test func autorepeatIsSuppressedAndNeverReArmsThePress() throws {
            let route = try Self.route(.capsLock)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .keyDown, keyCode: route.tapKeyCode, flags: 0, at: 0)
            let repeated = engine.handle(
                type: .keyDown, keyCode: route.tapKeyCode, flags: 0, isAutorepeat: true, at: 0.5)
            #expect(repeated.decision == .suppress)
            #expect(
                engine.handle(type: .keyUp, keyCode: route.tapKeyCode, flags: 0, at: 1).effect
                    == .unusedPress(heldFor: 1))
        }

        @Test func aRawCapsLockPassesAndReportsTheLostRemap() throws {
            var engine = HyperKeyEngine(route: try Self.route(.capsLock))
            let raw = engine.handle(type: .flagsChanged, keyCode: kVK_CapsLock, flags: 0x10000, at: 2)
            #expect(raw == HyperKeyEngine.Result(decision: .pass, effect: .unmappedCapsLock))
        }

        @Test func secureInputCompatibilityStillReportsAnUnusedPress() throws {
            let route = try Self.route(.capsLock, secureInputCompatible: true)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0x2000, at: 0)
            let release = engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0, at: 0.2)
            #expect(release.effect == .unusedPress(heldFor: 0.2))
        }

        @Test func aPressBegunInsideSecureInputNeverCountsAsUnused() throws {
            let route = try Self.route(.capsLock, secureInputCompatible: true)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(
                type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0x2000, at: 1, insideSecureInput: true)
            #expect(
                engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0, at: 1.2).effect == nil
            )
        }

        @Test func aModifierHyperKeyHasNoQuickPress() throws {
            let route = try Self.route(.rightOption)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0x40, at: 0)
            #expect(
                engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0, at: 0.1).effect == nil
            )
        }

        // MARK: Quick Press

        @Test(
            arguments: [
                (
                    HyperKeyQuickPress.originalKey, 0.01, true, false,
                    HyperKeyQuickPress.Effect.setCapsLock(false)
                ),
                (.originalKey, 0.01, true, true, .setCapsLock(false)),
                (.originalKey, 0.074, false, false, nil),
                (.originalKey, 0.076, false, false, .setCapsLock(true)),
                (.originalKey, 0.149, false, true, .switchInputSource),
                (.originalKey, 0.151, false, true, .setCapsLock(true)), (.escape, 5, true, true, .escape),
                (.none, 0.5, false, false, nil)
            ] as [(HyperKeyQuickPress, TimeInterval, Bool, Bool, HyperKeyQuickPress.Effect?)])
        func quickPressActsOnHowLongTheKeyWasHeld(
            _ quickPress: HyperKeyQuickPress, _ held: TimeInterval, _ capsLockOn: Bool,
            _ switchesInputSource: Bool,
            _ expected: HyperKeyQuickPress.Effect?
        ) {
            let effect = quickPress.effect(
                heldFor: held, capsLockOn: capsLockOn, switchesInputSource: switchesInputSource)
            #expect(effect == expected)
        }

        // MARK: Forwarded keyboards

        private static func forwarding() throws -> HyperKeyEngine {
            var engine = HyperKeyEngine(route: try route(.capsLock, secureInputCompatible: true))
            engine.setForwarding(true)
            return engine
        }

        @Test func quartzAndPhysicalReleasesPairByTimestampInEitherOrder() throws {
            var engine = try Self.forwarding()
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 0)
            let release = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 0.25, timestamp: 10)
            #expect(release.effect == nil, "Quartz asks no second Quick Press while the keyboard handles it")
            #expect(
                engine.physicalRelease(timestamp: 10, heldFor: 0.2) == 0.2,
                "a later physical release confirms it"
            )
            #expect(
                engine.physicalRelease(timestamp: 20, heldFor: 0.3) == nil, "an earlier one waits for Quartz")
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 0.5)
            let quartz = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 0.9, timestamp: 20)
            #expect(
                quartz.effect == .unusedPress(heldFor: 0.3), "Quartz's release takes the physical duration")
        }

        @Test func aTapTimeoutDiscardsQuartzEvidenceWaitingForThePhysicalRelease() throws {
            var engine = try Self.forwarding()
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 1)
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 1.25, timestamp: 30)
            _ = engine.reset()
            #expect(engine.physicalRelease(timestamp: 30, heldFor: 0.25) == nil)
        }

        @Test func batchedQuartzReleasesWaitAndAConsumedReleaseCannotToggleTwice() throws {
            var engine = try Self.forwarding()
            for stamp: UInt64 in [40, 50] {
                _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 2)
                let release = engine.handle(
                    type: .flagsChanged, keyCode: 62, flags: 0, at: 2.25, timestamp: stamp)
                #expect(release.effect == nil, "release \(stamp) arrives before the HID callbacks")
            }
            #expect(
                engine.physicalRelease(timestamp: 50, heldFor: 0.125) == 0.125,
                "no claim on the next solo tap")
            #expect(engine.physicalRelease(timestamp: 50, heldFor: 0.125) == nil)
        }

        @Test func returningToTheLocalMacRestoresQuartzQuickPress() throws {
            var engine = try Self.forwarding()
            engine.setForwarding(false)
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 5)
            #expect(
                engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 5.25).effect
                    == .unusedPress(heldFor: 0.25))
        }

        @Test func aPressSpanningAChangeOfFocusIsCancelled() throws {
            var engine = HyperKeyEngine(route: try Self.route(.capsLock, secureInputCompatible: true))
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 6)
            engine.setForwarding(true)
            engine.setForwarding(false)
            #expect(engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 6.25).effect == nil)
        }

        private static let mappings = [HIDKeyMapping.capsLockToRightControl, .capsLockToF18]
        private static let keyJ: UInt64 = 0x7_0000_000D
        private static let leftShiftUsage: UInt64 = 0x7_0000_00E1

        /// Each mapping's press arrives as its source or its destination usage, by keyboard.
        @Test(arguments: mappings, [false, true])
        func aPhysicalSoloTapTogglesOnce(_ mapping: HIDKeyMapping, _ asDestination: Bool) {
            let trigger = asDestination ? mapping.destination : mapping.source
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: trigger, down: true, at: 1)
            #expect(press.handle(device: 1, usage: trigger, down: false, at: 1.25) == 0.25)
            #expect(
                press.handle(device: 1, usage: trigger, down: false, at: 1.26) == nil, "a duplicate release")
        }

        @Test(arguments: mappings, [false, true])
        func aKeySeenOnlyOnTheKeyboardDisqualifiesThePress(_ mapping: HIDKeyMapping, _ asDestination: Bool) {
            let trigger = asDestination ? mapping.destination : mapping.source
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: trigger, down: true, at: 2)
            _ = press.handle(device: 1, usage: Self.keyJ, down: true, at: 2.1)
            _ = press.handle(device: 1, usage: Self.keyJ, down: false, at: 2.15)
            #expect(press.handle(device: 1, usage: trigger, down: false, at: 2.25) == nil)
        }

        @Test(arguments: mappings)
        func disconnectingTheKeyboardCancelsTheHold(_ mapping: HIDKeyMapping) {
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: mapping.source, down: true, at: 3)
            press.remove(device: 1)
            #expect(press.handle(device: 1, usage: mapping.source, down: false, at: 4) == nil)
        }

        @Test(arguments: mappings)
        func anotherKeyboardsShiftJoinsTheChord(_ mapping: HIDKeyMapping) {
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: mapping.source, down: true, at: 5)
            _ = press.handle(device: 2, usage: Self.leftShiftUsage, down: true, at: 5.1)
            #expect(press.handle(device: 1, usage: mapping.source, down: false, at: 5.25) == nil)
        }

        @Test(arguments: mappings)
        func releasingAHeldShiftJoinsTheChordLikeQuartzFlagsChanged(_ mapping: HIDKeyMapping) {
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: mapping.source, down: true, at: 6)
            _ = press.handle(device: 1, usage: Self.leftShiftUsage, down: false, at: 6.1)
            #expect(press.handle(device: 1, usage: mapping.source, down: false, at: 6.25) == nil)
        }

        @Test(arguments: mappings, [0x00FF_0000_0003, 0xFF01_0000_0003] as [UInt64])
        func releasingFnWhileTheKeyIsHeldCancelsASoloPress(_ mapping: HIDKeyMapping, _ fn: UInt64) {
            var press = PhysicalHyperKeyPress(mapping: mapping)
            _ = press.handle(device: 1, usage: mapping.source, down: true, at: 7)
            _ = press.handle(device: 1, usage: fn, down: false, at: 7.1)
            #expect(press.handle(device: 1, usage: mapping.source, down: false, at: 7.25) == nil)
        }

        @Test func anUnremappedPhysicalCapsLockCannotAuthorizeQuickPress() throws {
            var engine = try Self.forwarding()
            var press = PhysicalHyperKeyPress(mapping: .capsLockToRightControl)
            _ = press.handle(device: 1, usage: HIDKeyMapping.capsLock, down: true, at: 1)
            let duration = press.handle(device: 1, usage: HIDKeyMapping.capsLock, down: false, at: 1.25)
            #expect(duration.flatMap { engine.physicalRelease(timestamp: 100, heldFor: $0) } == nil)
            _ = engine.handle(
                type: .flagsChanged, keyCode: kVK_CapsLock, flags: 0x10000, at: 1.25, timestamp: 100)
            _ = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0x2000, at: 2)
            let later = engine.handle(type: .flagsChanged, keyCode: 62, flags: 0, at: 2.25, timestamp: 200)
            #expect(later.effect == nil, "a later remapped press cannot claim the raw release")
        }

        /// F18 arrives as key-down and key-up, so its route is the one without Secure Input support.
        private static func forwardingF18() throws -> HyperKeyEngine {
            var engine = HyperKeyEngine(route: try route(.capsLock))
            engine.setForwarding(true)
            return engine
        }

        @Test func anF18SoloReleaseConfirmsItsPhysicalPress() throws {
            var engine = try Self.forwardingF18()
            _ = engine.physicalRelease(timestamp: 100, heldFor: 0.25)
            _ = engine.handle(type: .keyDown, keyCode: kVK_F18, flags: 0, at: 1)
            let release = engine.handle(type: .keyUp, keyCode: kVK_F18, flags: 0, at: 1.25, timestamp: 100)
            #expect(release.effect == .unusedPress(heldFor: 0.25))
        }

        @Test func theReleaseOfAnInterruptedF18PressCannotConfirmASoloTap() throws {
            var engine = try Self.forwardingF18()
            _ = engine.handle(type: .keyDown, keyCode: kVK_F18, flags: 0, at: 2)
            _ = engine.reset()
            _ = engine.physicalRelease(timestamp: 200, heldFor: 0.25)
            #expect(
                engine.handle(type: .keyUp, keyCode: kVK_F18, flags: 0, at: 2.25, timestamp: 200).effect
                    == nil)
        }

        @Test func reportsFromDifferentKeyboardsMatchOutOfTimestampOrder() {
            var releases = ForwardedQuickPress()
            _ = releases.confirm(.keyboard, timestamp: 90, duration: 0.25)
            _ = releases.confirm(.keyboard, timestamp: 80, duration: 0.125)
            #expect(releases.confirm(.quartz, timestamp: 80, duration: 1) == 0.125)
            #expect(
                releases.confirm(.quartz, timestamp: 90, duration: 1) == 0.25, "each keeps its own duration")
        }

        // MARK: Interruption

        @Test func anInterruptedF18PressNeedsOneSynthesizedRelease() throws {
            let route = try Self.route(.capsLock)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .keyDown, keyCode: route.tapKeyCode, flags: 0, at: 0)
            let needsRelease = engine.reset()
            let needsAnotherRelease = engine.reset()
            #expect(needsRelease)
            #expect(!needsAnotherRelease, "a repeated reset emits no extra release")
        }

        @Test func aReleaseAfterCancellationIsSwallowedAndTheNextPressRecovers() throws {
            let route = try Self.route(.capsLock)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .keyDown, keyCode: route.tapKeyCode, flags: 0, at: 0)
            _ = engine.reset()
            let dropped = engine.handle(type: .keyUp, keyCode: route.tapKeyCode, flags: 0, at: 0.1)
            #expect(dropped.decision == .suppress)
            #expect(dropped.effect == nil, "it replays no action")
            _ = engine.handle(type: .keyDown, keyCode: route.tapKeyCode, flags: 0, at: 1)
            #expect(engine.isActive)
        }

        @Test func anInterruptedModifierNeedsNoSynthesizedReleaseAndItsOwnStillClears() throws {
            let route = try Self.route(.capsLock, secureInputCompatible: true)
            var engine = HyperKeyEngine(route: route)
            _ = engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0x2000, at: 0)
            let needsRelease = engine.reset()
            #expect(!needsRelease)
            let release = engine.handle(type: .flagsChanged, keyCode: route.tapKeyCode, flags: 0, at: 0.1)
            #expect(release.decision == Self.releasedChord)
            #expect(release.effect == nil)
        }
    }
}

extension HyperKeyEngine.Decision {
    fileprivate var rewrittenFlags: UInt64? {
        guard case .rewrite(let flags, _, _) = self else { return nil }
        return flags
    }
}
