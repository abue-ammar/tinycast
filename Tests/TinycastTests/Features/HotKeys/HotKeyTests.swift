import AppKit
import Carbon.HIToolbox
import Foundation
import Testing

@testable import Tinycast

extension HotKeysSuite {
    @MainActor
    @Suite("Bindings")
    struct HotKeyTests {
        /// Enough of a US layout to spell with; the app reads its own through `ASCIIKeyboardLayout`.
        private static let usKeys = [
            kVK_ANSI_K: "k", kVK_ANSI_1: "1", kVK_ANSI_Keypad1: "1", kVK_ANSI_Slash: "/", kVK_ANSI_Equal: "="
        ]
        nonisolated private static let hyperModifiers = controlKey | optionKey | shiftKey | cmdKey
        private static let plain = HotKeySpelling(characters: usKeys, hyperModifiers: nil)
        private static let withHyper = HotKeySpelling(characters: usKeys, hyperModifiers: hyperModifiers)

        nonisolated private static func combo(_ keyCode: Int, _ modifiers: Int) -> HotKeyBinding {
            .combo(KeyShortcut(carbonKeyCode: keyCode, carbonModifiers: modifiers))
        }

        nonisolated private static func shortcut(_ flags: NSEvent.ModifierFlags) -> KeyShortcut {
            KeyShortcut(carbonKeyCode: kVK_ANSI_G, carbonModifiers: KeyShortcut.carbonModifiers(from: flags))
        }

        private static func caps(_ flags: NSEvent.ModifierFlags, includesShift: Bool?) -> [String] {
            KeyShortcut.collapsedModifierSymbols(
                from: flags, hyperChord: includesShift.map { KeyShortcut.hyperChord(includesShift: $0) })
        }

        private static func roundTripped(_ binding: HotKeyBinding) throws -> HotKeyBinding {
            try JSONDecoder().decode(HotKeyBinding.self, from: JSONEncoder().encode(binding))
        }

        // MARK: Spelling

        @Test(arguments: [
            (combo(kVK_LeftArrow, controlKey | optionKey), "ctrl+option+left", false),
            (combo(kVK_ANSI_K, shiftKey | cmdKey), "shift+cmd+k", false),
            (combo(kVK_Space, optionKey), "option+space", false), (combo(kVK_F5, 0), "f5", false),
            (combo(kVK_ANSI_Slash, cmdKey), "cmd+/", false),
            (combo(kVK_UpArrow, kEventKeyModifierFnMask | controlKey), "fn+ctrl+up", false),
            (combo(kVK_ANSI_Keypad1, cmdKey), "cmd+keypad-1", false),
            (combo(kVK_ANSI_1, cmdKey), "cmd+1", false),
            (combo(110, controlKey), "ctrl+key-110", false), (.doubleTap(.command), "double-tap cmd", false),
            (.doubleTap(.control), "double-tap ctrl", false), (.globe, "globe", false),
            (.doubleGlobe, "double-tap globe", false), (combo(kVK_ANSI_K, hyperModifiers), "hyper+k", true),
            (combo(kVK_ANSI_K, controlKey | optionKey | cmdKey), "ctrl+option+cmd+k", true)
        ])
        func bindingSpellsAndReadsBack(_ binding: HotKeyBinding, _ text: String, _ hasHyperKey: Bool) {
            let spelling = hasHyperKey ? Self.withHyper : Self.plain
            #expect(spelling.text(for: binding) == text)
            #expect(spelling.binding(from: text) == binding)
        }

        @Test(arguments: [
            (" Command+Shift+K ", combo(kVK_ANSI_K, shiftKey | cmdKey)),
            ("alt+space", combo(kVK_Space, optionKey)),
            ("double-tap command", .doubleTap(.command))
        ])
        func modifiersReadInAnyOrderCaseAndAlias(_ text: String, _ binding: HotKeyBinding) {
            #expect(Self.plain.binding(from: text) == binding)
        }

        @Test func withoutAHyperKeyTheChordIsSpelledOut() {
            #expect(
                Self.plain.text(for: Self.combo(kVK_ANSI_K, Self.hyperModifiers)) == "ctrl+option+shift+cmd+k"
            )
            #expect(Self.plain.binding(from: "hyper+k") == nil)
        }

        @Test func aLayoutsPlusKeyIsSpelledAfterTheSeparator() {
            let spelling = HotKeySpelling(characters: [kVK_ANSI_Equal: "+"], hyperModifiers: nil)
            #expect(spelling.binding(from: "cmd++") == Self.combo(kVK_ANSI_Equal, cmdKey))
        }

        @Test(arguments: ["k", "shift+k", "cmd+", "cmd+nope", "cmd+key-999", "double-tap fn", "left cmd+k"])
        func whatTheRecorderRefusesDoesNotRead(_ text: String) {
            #expect(Self.plain.binding(from: text) == nil)
        }

        // MARK: Globe

        private struct GlobeKey {
            var detector = ModifierKeyDetector()
            var isDown = false

            mutating func send(
                _ down: Bool, at time: TimeInterval, physical: Bool = true, withShift: Bool = false
            ) -> HotKeyBinding? {
                if physical { isDown = down }
                var keys: Set<ModifierKey> = isDown ? [.globe] : []
                if withShift { keys.insert(.leftShift) }
                guard case .released(let key, let doubleTap, false) = detector.handle(keys, at: time) else {
                    return nil
                }
                return doubleTap ? key.doubleBinding : key.singleBinding
            }
        }

        @Test func aLoneGlobeFiresOnRelease() {
            var globe = GlobeKey()
            #expect(globe.send(true, at: 0) == nil)
            #expect(globe.send(false, at: 0.05) == .globe)
        }

        @Test func twoQuickGlobePressesFormADoubleTap() {
            var globe = GlobeKey()
            _ = globe.send(true, at: 0)
            _ = globe.send(false, at: 0.05)
            #expect(globe.send(false, at: 0.10) == nil, "a release without a press does nothing")
            #expect(globe.send(true, at: 0.25) == nil, "the second press waits for its release")
            #expect(globe.send(false, at: 0.30) == .doubleGlobe)
        }

        @Test func anotherModifierCancelsGlobe() {
            var globe = GlobeKey()
            _ = globe.send(true, at: 1)
            _ = globe.send(true, at: 1.02, physical: false, withShift: true)
            #expect(globe.send(false, at: 1.05) == nil)
        }

        @Test func aKeyPressOrClickCancelsGlobe() {
            var globe = GlobeKey()
            _ = globe.send(true, at: 2)
            globe.detector.cancel()
            #expect(globe.send(false, at: 2.05) == nil)
        }

        @Test func anFKeyCannotStartOrFinishGlobe() {
            var globe = GlobeKey()
            #expect(globe.send(true, at: 3, physical: false) == nil)
            #expect(globe.send(false, at: 3.05, physical: false) == nil)
        }

        @Test func aLateSecondGlobePressStartsANewTap() {
            var globe = GlobeKey()
            _ = globe.send(true, at: 4)
            #expect(globe.send(false, at: 4.05) == .globe)
            _ = globe.send(true, at: 4.40)
            #expect(globe.send(false, at: 4.45) == .globe)
        }

        @Test func holdingGlobeIsNotATap() {
            var globe = GlobeKey()
            _ = globe.send(true, at: 5)
            #expect(globe.send(false, at: 5.30) == nil)
        }

        @Test(arguments: [HotKeyBinding.globe, .doubleGlobe])
        func globeBindingRoundTripsThroughTheExistingFormat(_ binding: HotKeyBinding) throws {
            #expect(try Self.roundTripped(binding) == binding)
        }

        @Test func globeDrawsMonochromeKeycaps() {
            #expect(HotKeyBinding.globe.keycaps == ["🌐︎"])
            #expect(HotKeyBinding.doubleGlobe.keycaps == ["🌐︎", "🌐︎"])
        }

        @Test func globeAloneModifiesALetterWithCarbonsFnBit() throws {
            let shortcut = try #require(KeyShortcut(keyCode: kVK_ANSI_J, modifierFlags: [.function]))
            #expect(shortcut.carbonModifiers == kEventKeyModifierFnMask)
            #expect(shortcut.keycaps == ["🌐︎", "J"])
        }

        @Test func globeCombinesWithOrdinaryModifiers() {
            let shortcut = KeyShortcut(keyCode: kVK_ANSI_J, modifierFlags: [.function, .command])
            #expect(shortcut?.modifierFlags == [.function, .command])
        }

        @Test func decodingKeepsFnButDiscardsUnrelatedBits() {
            let decoded = KeyShortcut(carbonKeyCode: kVK_ANSI_J, carbonModifiers: Int.max)
            #expect(
                decoded.carbonModifiers
                    == KeyShortcut.carbonModifiers(from: [.function, .control, .option, .shift, .command]))
        }

        // MARK: Sided modifiers

        @Test(
            arguments: [
                (0x1, ModifierKey.leftControl), (0x2000, .rightControl), (0x20, .leftOption),
                (0x40, .rightOption),
                (0x2, .leftShift), (0x4, .rightShift), (0x8, .leftCommand), (0x10, .rightCommand)
            ] as [(UInt64, ModifierKey)])
        func aSidedKeyComesFromItsOwnDeviceFlag(_ mask: UInt64, _ key: ModifierKey) {
            #expect(ModifierKey.held(in: mask | 0xFFFF_0000, globeDown: false) == [key])
        }

        @Test func onlyAPhysicalGlobeTransitionIntroducesGlobe() {
            #expect(ModifierKey.held(in: 0, globeDown: true) == [.globe])
        }

        @Test func deviceFlagsDistinguishBothCommandKeys() {
            #expect(ModifierKey.held(in: 0x18, globeDown: false) == [.leftCommand, .rightCommand])
        }

        @Test func genericFlagsAndCapsLockCannotInventAPhysicalKey() {
            #expect(ModifierKey.held(in: 0xFFFF_0080, globeDown: false).isEmpty)
        }

        @Test(arguments: ModifierKey.allCases)
        func sidedBindingsPersistWithoutLosingTheirSide(_ key: ModifierKey) throws {
            #expect(try Self.roundTripped(key.singleBinding) == key.singleBinding)
            #expect(try Self.roundTripped(key.doubleBinding) == key.doubleBinding)
        }

        @Test(arguments: ModifierKey.allCases)
        func sidedBindingsRoundTripInTheSettingsFile(_ key: ModifierKey) {
            for binding in [key.singleBinding, key.doubleBinding] {
                #expect(Self.plain.binding(from: Self.plain.text(for: binding)) == binding)
            }
        }

        @Test(arguments: ModifierKey.allCases)
        func aSidedKeyPressesAtOnceAndTapsOnRelease(_ key: ModifierKey) {
            var detector = ModifierKeyDetector()
            #expect(detector.handle([key], at: 0) == .pressed(key))
            #expect(detector.handle([], at: 0.05) == .released(key, doubleTap: false, held: false))
            _ = detector.handle([key], at: 0.2)
            #expect(detector.handle([], at: 0.25) == .released(key, doubleTap: true, held: false))
        }

        @Test(arguments: ModifierKey.allCases)
        func aSidedKeyCanBeRecordedByHolding(_ key: ModifierKey) {
            var detector = ModifierKeyDetector()
            _ = detector.handle([key], at: 1)
            #expect(detector.handle([], at: 2) == .released(key, doubleTap: false, held: true))
        }

        @Test(arguments: ModifierKey.allCases)
        func aChordCannotFinishASidedHold(_ key: ModifierKey) {
            var detector = ModifierKeyDetector()
            _ = detector.handle([key], at: 3)
            detector.cancel()
            #expect(detector.handle([], at: 4) == nil)
        }

        @Test(arguments: ModifierKey.allCases)
        func resetDiscardsAHeldSidedKey(_ key: ModifierKey) {
            var detector = ModifierKeyDetector()
            _ = detector.handle([key], at: 5)
            detector.reset()
            #expect(detector.handle([], at: 6) == nil)
        }

        @Test func oppositeSidesCannotCompleteEachOthersDoubleTap() {
            var detector = ModifierKeyDetector()
            _ = detector.handle([.leftCommand], at: 0)
            _ = detector.handle([], at: 0.05)
            _ = detector.handle([.rightCommand], at: 0.1)
            #expect(detector.handle([], at: 0.15) == .released(.rightCommand, doubleTap: false, held: false))
        }

        @Test func holdingBothCommandKeysCancelsTheLonePress() {
            var detector = ModifierKeyDetector()
            _ = detector.handle([.leftCommand], at: 1)
            #expect(detector.handle([.leftCommand, .rightCommand], at: 1.1) == .cancelled)
            #expect(detector.handle([.rightCommand], at: 1.2) == .cancelled, "unwinding starts no fresh hold")
            #expect(detector.handle([], at: 1.3) == nil, "the chord's release triggers no tap")
        }

        @Test func thePhysicalSideShowsInEveryShortcutDisplay() {
            #expect(ModifierKey.leftCommand.singleBinding.keycaps == ["Left", "⌘"])
        }

        @Test func differentSidesCanHoldSeparateActions() {
            #expect(!HotKeyBinding.modifier(.leftCommand).conflicts(with: .modifier(.rightCommand)))
        }

        @Test func genericAndSidedDoubleTapsOverlap() {
            #expect(HotKeyBinding.doubleTap(.command).conflicts(with: .doubleModifier(.leftCommand)))
        }

        @Test func aSingleAndDoubleTapCanCoexist() {
            #expect(!HotKeyBinding.modifier(.leftCommand).conflicts(with: .doubleModifier(.leftCommand)))
        }

        @Test func aHoldReservesItsKeyAcrossSingleAndDoubleTaps() {
            let hold = HotKeyBinding.modifier(.leftCommand)
            #expect(hold.conflicts(with: .doubleModifier(.leftCommand), holdsModifier: true))
            #expect(
                hold.conflicts(with: .doubleTap(.command), holdsModifier: true), "nor a generic double tap")
        }

        // MARK: Double-tap modifiers

        @Test func exactlyTheFourMacModifiersAreEligible() {
            #expect(DoubleTapModifier.allCases.count == 4)
            #expect(Set(DoubleTapModifier.allCases.map(\.glyph)) == ["⌃", "⌥", "⇧", "⌘"])
        }

        @Test(arguments: DoubleTapModifier.allCases)
        func aDoubleTapRendersAsItsGlyphTwice(_ modifier: DoubleTapModifier) {
            #expect(modifier.keycaps == [modifier.glyph, modifier.glyph])
        }

        @Test func rawValuesPersistInCanonicalOrder() {
            #expect(DoubleTapModifier.allCases.map(\.rawValue) == ["control", "option", "shift", "command"])
        }

        // MARK: Layout

        nonisolated private static let paletteChordKeys = [
            kVK_ANSI_K, kVK_ANSI_X, kVK_ANSI_Q, kVK_ANSI_Comma, kVK_ANSI_Period
        ]

        @Test(arguments: paletteChordKeys)
        func theASCIICapableLayoutSpellsEveryPaletteChordKeyInASCII(_ keyCode: Int) throws {
            let character = try #require(ASCIIKeyboardLayout.character(for: keyCode))
            #expect(character.unicodeScalars.allSatisfy { $0.isASCII })
        }

        @Test(arguments: paletteChordKeys)
        func theLayoutsCommandTableKeepsEveryChordsLetter(_ keyCode: Int) {
            #expect(ASCIIKeyboardLayout.character(for: keyCode, modifiers: UInt32(cmdKey >> 8)) != nil)
        }

        // MARK: Built-in commands

        nonisolated private static let unbindable: Set<CommandID> = [.openInBrowser, .runShellCommand, .quit]

        @Test func launcherSearchKeepsTheExplicitEnglishName() {
            #expect(CommandID.createCustomCommand.englishName == "Create Custom Command")
        }

        @Test func microphoneMutePersistsUnderItsOwnKey() {
            let microphone = HotKeyAction.systemAction(id: .toggleMicrophoneMute).defaultsKey
            #expect(microphone == "hotkey.systemAction.toggle-microphone-mute")
            #expect(microphone != HotKeyAction.systemAction(id: .toggleMute).defaultsKey)
        }

        @Test func onlyTheQueryDrivenPairAndQuitAreUnbindable() {
            #expect(Set(CommandID.allCases.filter { $0.hotKeyAction == nil }) == Self.unbindable)
        }

        /// Keyed on the raw value, not the position, so reordering the enum cannot move a binding.
        @Test(arguments: CommandID.allCases.filter { !unbindable.contains($0) })
        func everyOtherCommandBindsToItsOwnActionAtLaunch(_ id: CommandID) {
            #expect(id.hotKeyAction == .command(id))
            #expect(id.hotKeyAction?.defaultsKey == "hotkey.\(id.rawValue)")
            #expect(HotKeyAction.builtInActions.contains(.command(id)))
        }

        @Test func theLauncherToggleIsBindableWithoutACommandRow() {
            #expect(HotKeyAction.builtInActions.contains(.togglePalette))
        }

        @Test(arguments: BuiltInQuickAction.allCases)
        func eachQuickActionsCommandCarriesItsTitle(_ action: BuiltInQuickAction) {
            #expect(CommandID(action).name == action.title)
        }

        @Test func noTwoQuickActionsShareALauncherCommand() {
            #expect(
                Set(BuiltInQuickAction.allCases.map(CommandID.init)).count
                    == BuiltInQuickAction.allCases.count)
        }

        @Test func noTwoBuiltInActionsShareADefaultsKey() {
            let actions = HotKeyAction.builtInActions
            #expect(Set(actions.map(\.defaultsKey)).count == actions.count)
        }

        // MARK: The Hyper chord

        @Test func hyperIsExactlyControlOptionCommandWithShiftOnlyWhenIncluded() {
            #expect(KeyShortcut.hyperChord(includesShift: false) == [.control, .option, .command])
            #expect(KeyShortcut.hyperChord(includesShift: true) == [.control, .option, .shift, .command])
        }

        @Test(arguments: [false, true])
        func theChordCollapsesToALoneStar(_ includesShift: Bool) {
            let chord = KeyShortcut.hyperChord(includesShift: includesShift)
            #expect(Self.caps(chord, includesShift: includesShift) == ["✦"])
            #expect(
                Self.caps(chord.union(.capsLock), includesShift: includesShift) == ["✦"],
                "despite a stray flag")
        }

        @Test(arguments: [false, true])
        func withoutAHyperKeyTheChordRendersLiterally(_ includesShift: Bool) {
            let chord = KeyShortcut.hyperChord(includesShift: includesShift)
            #expect(Self.caps(chord, includesShift: nil) == KeyShortcut.modifierSymbols(from: chord))
        }

        /// ⌃⌥⌘ is a subset of ⌃⌥⇧⌘, so only the shift-off chord can collapse under the wider set.
        @Test(
            arguments: [
                ([.control, .option, .command], true, ["⌃", "⌥", "⌘"]),
                ([.control, .option, .shift, .command], false, ["✦", "⇧"]),
                ([.command, .shift], false, ["⇧", "⌘"])
            ] as [(NSEvent.ModifierFlags, Bool, [String])])
        func onlyTheExactChordCollapses(
            _ flags: NSEvent.ModifierFlags, _ includesShift: Bool, _ expected: [String]
        ) {
            #expect(Self.caps(flags, includesShift: includesShift) == expected)
        }

        @Test func recordingWhileHyperIsHeldCapturesExactlyTheChord() {
            let recorded = KeyShortcut(
                keyCode: kVK_ANSI_G, modifierFlags: KeyShortcut.hyperChord(includesShift: true))
            #expect(
                recorded?.carbonModifiers
                    == Self.shortcut([.control, .option, .shift, .command]).carbonModifiers)
        }

        private static let narrow = shortcut([.control, .option, .command])
        private static let wide = shortcut([.control, .option, .shift, .command])

        @Test func theChordFollowsIncludeShiftBothWays() {
            #expect(Self.narrow.retargetingHyper(includesShift: true) == Self.wide)
            #expect(Self.wide.retargetingHyper(includesShift: false) == Self.narrow)
            #expect(
                Self.narrow.retargetingHyper(includesShift: true).retargetingHyper(includesShift: false)
                    == Self.narrow)
        }

        /// Idempotent, so an import can't corrupt a chord that already matches.
        @Test(arguments: [false, true])
        func retargetingAMatchingChordChangesNothing(_ includesShift: Bool) {
            let target = includesShift ? Self.wide : Self.narrow
            #expect(target.retargetingHyper(includesShift: includesShift) == target)
        }

        @Test func retargetingMovesOnlyTheModifiers() {
            #expect(Self.narrow.retargetingHyper(includesShift: true).carbonKeyCode == kVK_ANSI_G)
        }

        @Test func retargetingKeepsAStrayFlagOut() {
            #expect(
                Self.shortcut([.control, .option, .command, .capsLock]).retargetingHyper(includesShift: true)
                    == Self.wide)
        }

        @Test(
            arguments: [[.command, .shift], [.option], [.control, .option], []] as [NSEvent.ModifierFlags],
            [false, true])
        func aShortcutThatIsNotAHyperChordStaysAsRecorded(
            _ flags: NSEvent.ModifierFlags, _ includesShift: Bool
        ) {
            let shortcut = Self.shortcut(flags)
            #expect(shortcut.retargetingHyper(includesShift: includesShift) == shortcut)
        }

        @Test(arguments: [false, true])
        func aHyperComboAnswersToControlInsideSecureInput(_ includesShift: Bool) {
            let chord = KeyShortcut.hyperChord(includesShift: includesShift)
            #expect(Self.shortcut(chord).secureInputEquivalent(of: chord) == Self.shortcut(.control))
            #expect(
                Self.shortcut([.control, .command]).secureInputEquivalent(of: chord) == nil,
                "short of the chord")
        }

        @Test func aModifierBeyondTheChordSurvivesIntoTheSecureInputEquivalent() {
            let narrow = KeyShortcut.hyperChord(includesShift: false)
            #expect(
                Self.shortcut(narrow.union(.shift)).secureInputEquivalent(of: narrow)
                    == Self.shortcut([.control, .shift]))
        }

        // MARK: Recorder keycaps

        @Test(arguments: [
            (ModifierKey.leftControl, "L", "⌃"), (.rightControl, "R", "⌃"), (.leftOption, "L", "⌥"),
            (.rightOption, "R", "⌥"), (.leftShift, "L", "⇧"), (.rightShift, "R", "⇧"),
            (.leftCommand, "L", "⌘"),
            (.rightCommand, "R", "⌘")
        ])
        func aSidedKeyShowsACompactSideLabelAndOneCap(_ key: ModifierKey, _ prefix: String, _ glyph: String) {
            #expect(key.singleBinding.recorderPrefix == prefix)
            #expect(key.singleBinding.recorderKeycaps == [glyph])
            #expect(key.doubleBinding.recorderPrefix == nil)
            #expect(key.doubleBinding.keycaps == [glyph, glyph])
            #expect(key.doubleBinding.recorderKeycaps == [glyph, glyph])
        }

        @Test(arguments: [
            HotKeyBinding.globe, .doubleGlobe, .doubleTap(.command), .combo(shortcut([.command, .shift]))
        ])
        func anUnsidedBindingKeepsItsCapsWithoutALabel(_ binding: HotKeyBinding) {
            #expect(binding.recorderPrefix == nil)
            #expect(binding.recorderKeycaps == binding.keycaps)
        }

        // MARK: Hyper beside the sided modifiers

        struct HyperPress: Sendable, CustomTestStringConvertible {
            let key: HyperKeyPhysicalKey
            let includesShift: Bool

            static let all = [false, true].flatMap { includesShift in
                [
                    .capsLock, .rightControl, .rightOption, .rightCommand, .rightShift, .leftControl,
                    .leftOption,
                    .leftCommand, .leftShift
                ]
                .map { HyperPress(key: $0, includesShift: includesShift) }
            }

            var chord: NSEvent.ModifierFlags { KeyShortcut.hyperChord(includesShift: includesShift) }

            /// Hyper adds left device bits; a remapped right key may retain its own bit too.
            var flags: NSEvent.ModifierFlags {
                let leftBits: UInt64 = includesShift ? 0x2B : 0x29
                let residue: UInt64 =
                    switch key {
                    case .rightControl: 0x2000
                    case .rightOption: 0x40
                    case .rightCommand: 0x10
                    case .rightShift: includesShift ? 0x4 : 0
                    default: 0
                    }
                return NSEvent.ModifierFlags(rawValue: chord.rawValue | UInt(leftBits | residue))
            }

            var keys: Set<ModifierKey> { ModifierKey.held(in: UInt64(flags.rawValue), globeDown: false) }

            var testDescription: String { "\(key), Include Shift \(includesShift)" }
        }

        @Test(arguments: HyperPress.all)
        func hyperNeverLooksLikeALonePhysicalKey(_ hyper: HyperPress) {
            #expect(hyper.keys.count >= 3)
        }

        /// The displayed chord is the app's one global; this test sets it and puts it back unsuspended.
        @Test(arguments: HyperPress.all)
        func recordingHyperDiscardsDeviceBitsAndKeepsItsGlyph(_ hyper: HyperPress) throws {
            let displayed = KeyShortcut.displayedHyperChord
            defer { KeyShortcut.displayedHyperChord = displayed }
            let chord = hyper.chord
            KeyShortcut.displayedHyperChord = { chord }

            let recorded = try #require(KeyShortcut(keyCode: kVK_ANSI_G, modifierFlags: hyper.flags))
            #expect(recorded == Self.shortcut(chord))
            #expect(HotKeyBinding.combo(recorded).recorderKeycaps == ["✦", "G"])
            #expect(HotKeyBinding.combo(recorded).recorderPrefix == nil)
        }

        @Test(arguments: HyperPress.all, [0.05, 0.8])
        func hyperCannotStartAHoldOrCompleteATap(_ hyper: HyperPress, _ duration: TimeInterval) {
            var sided = ModifierKeyDetector()
            var generic = DoubleTapDetector()
            let keys = hyper.keys
            let modifiers = Set(keys.compactMap(\.modifier))
            for time in [0.0, 1.0] {
                #expect(sided.handle(keys, at: time) == .cancelled, "no lone-key hold at \(time)")
                #expect(sided.handle(keys, at: time + 0.01) == nil, "repeated flags start no hold at \(time)")
                #expect(sided.handle([], at: time + duration) == nil, "release completes no tap at \(time)")
                #expect(
                    generic.handle(.modifiers(modifiers, hasOtherModifiers: false), at: time) == nil,
                    "not a generic modifier tap at \(time)")
                #expect(
                    generic.handle(.modifiers([], hasOtherModifiers: false), at: time + duration) == nil,
                    "release never double-taps at \(time)")
            }
        }

        @Test(arguments: HyperPress.all, ModifierKey.allCases)
        func hyperCancelsAndInterruptsAnotherKey(_ hyper: HyperPress, _ survivor: ModifierKey) {
            let keys = hyper.keys
            var detector = ModifierKeyDetector()
            _ = detector.handle([survivor], at: 0)
            #expect(
                detector.handle(keys.union([survivor]), at: 0.05) == .cancelled,
                "adding Hyper cancels the hold")
            #expect(detector.handle([survivor], at: 0.1) == .cancelled, "releasing Hyper restarts no hold")
            #expect(detector.handle([], at: 0.15) == nil, "unwinding Hyper fires no tap")
            _ = detector.handle([survivor], at: 0.2)
            #expect(
                detector.handle([], at: 0.25) == .released(survivor, doubleTap: false, held: false),
                "a fresh tap"
            )
            _ = detector.handle(keys, at: 0.3)
            _ = detector.handle([], at: 0.35)
            _ = detector.handle([survivor], at: 0.4)
            #expect(
                detector.handle([], at: 0.45) == .released(survivor, doubleTap: false, held: false),
                "Hyper interrupts an awaiting double tap")
        }

        // MARK: Double taps

        /// Drives `DoubleTapDetector` on a virtual clock, so every boundary is exact.
        private struct Taps {
            var detector = DoubleTapDetector()
            private(set) var fired: [DoubleTapModifier] = []

            mutating func press(
                _ modifiers: Set<DoubleTapModifier>, withOthers: Bool = false, at time: TimeInterval
            ) {
                if let modifier = detector.handle(
                    .modifiers(modifiers, hasOtherModifiers: withOthers), at: time)
                {
                    fired.append(modifier)
                }
            }

            mutating func release(withOthers: Bool = false, at time: TimeInterval) {
                press([], withOthers: withOthers, at: time)
            }

            mutating func otherInput(at time: TimeInterval) {
                if let modifier = detector.handle(.otherInput, at: time) { fired.append(modifier) }
            }

            mutating func tap(_ modifier: DoubleTapModifier, at time: TimeInterval, hold: TimeInterval = 0.05)
            {
                press([modifier], at: time)
                release(at: time + hold)
            }
        }

        @Test(arguments: DoubleTapModifier.allCases)
        func aCleanDoubleTapFiresButOneTapAloneDoesNot(_ modifier: DoubleTapModifier) {
            var taps = Taps()
            taps.tap(modifier, at: 0)
            #expect(taps.fired.isEmpty)
            taps.tap(modifier, at: 0.15)
            #expect(taps.fired == [modifier])
        }

        @Test func aDoubleTapFiresOnTheSecondReleaseNotTheSecondPress() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.press([.command], at: 0.15)
            #expect(taps.fired.isEmpty)
            taps.release(at: 0.20)
            #expect(taps.fired == [.command])
        }

        @Test func aHeldFirstPressIsNotATap() {
            var taps = Taps()
            taps.tap(.command, at: 0, hold: DoubleTapDetector.maxHold + 0.01)
            taps.tap(.command, at: 0.5)
            #expect(taps.fired.isEmpty)
        }

        @Test func aHeldSecondPressIsNotATap() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.tap(.command, at: 0.10, hold: DoubleTapDetector.maxHold + 0.01)
            #expect(taps.fired.isEmpty)
        }

        @Test func aSecondTapAfterTheGapDoesNotFire() {
            var taps = Taps()
            taps.tap(.command, at: 0, hold: 0.05)
            taps.tap(.command, at: 0.05 + DoubleTapDetector.maxGap + 0.01)
            #expect(taps.fired.isEmpty)
        }

        @Test func theSlowestQualifyingDoubleTapStillFires() {
            let epsilon = 0.001
            let hold = DoubleTapDetector.maxHold - epsilon
            var taps = Taps()
            taps.tap(.command, at: 0, hold: hold)
            taps.tap(
                .command, at: DoubleTapDetector.maxHold + DoubleTapDetector.maxGap - 2 * epsilon, hold: hold)
            #expect(taps.fired == [.command])
        }

        @Test func aLateSecondTapSeedsTheNextPair() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.tap(.command, at: 1.0)
            #expect(taps.fired.isEmpty)
            taps.tap(.command, at: 1.15)
            #expect(taps.fired == [.command])
        }

        @Test func aChordUnwindingToOneModifierIsNotATap() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.press([.command], at: 0.15)
            taps.press([.command, .shift], at: 0.17)
            taps.press([.command], at: 0.19)
            taps.release(at: 0.21)
            #expect(taps.fired.isEmpty)
        }

        @Test func doubleTappingATwoModifierChordDoesNotFire() {
            var taps = Taps()
            taps.press([.command, .shift], at: 0)
            taps.release(at: 0.05)
            taps.press([.command, .shift], at: 0.10)
            taps.release(at: 0.15)
            #expect(taps.fired.isEmpty)
        }

        @Test func twoDifferentModifiersAreNotADoubleTapButTheSecondStartsItsOwn() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.tap(.shift, at: 0.15)
            #expect(taps.fired.isEmpty)
            taps.tap(.shift, at: 0.30)
            #expect(taps.fired == [.shift])
        }

        /// A latched bit like Caps Lock would disqualify every press while it stays set.
        @Test func fnHeldAlongsideDisqualifiesThePress() {
            var taps = Taps()
            taps.press([.command], withOthers: true, at: 0)
            taps.release(withOthers: true, at: 0.05)
            taps.press([.command], withOthers: true, at: 0.10)
            taps.release(withOthers: true, at: 0.15)
            #expect(taps.fired.isEmpty)
        }

        @Test func aCleanPairAfterADisqualifiedPressStillFires() {
            var taps = Taps()
            taps.press([.command], withOthers: true, at: 0)
            taps.release(at: 0.05)
            taps.tap(.command, at: 0.10)
            taps.tap(.command, at: 0.25)
            #expect(taps.fired == [.command])
        }

        @Test func aKeyPressBetweenTapsCancelsThePair() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.otherInput(at: 0.08)
            taps.tap(.command, at: 0.15)
            #expect(taps.fired.isEmpty)
        }

        @Test func aShortcutThenTheModifierIsNotADoubleTap() {
            var taps = Taps()
            taps.press([.command], at: 0)
            taps.otherInput(at: 0.02)
            taps.release(at: 0.05)
            taps.tap(.command, at: 0.10)
            #expect(taps.fired.isEmpty)
        }

        @Test func aClickBetweenTapsCancelsThePair() {
            var taps = Taps()
            taps.tap(.option, at: 0)
            taps.otherInput(at: 0.10)
            taps.tap(.option, at: 0.14)
            #expect(taps.fired.isEmpty)
        }

        @Test func aTripleTapFiresOnceAndTheNextFullPairFiresAgain() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.tap(.command, at: 0.15)
            #expect(taps.fired == [.command])
            taps.tap(.command, at: 0.30)
            #expect(taps.fired == [.command])
            taps.tap(.command, at: 0.45)
            #expect(taps.fired == [.command, .command])
        }

        @Test func resetDropsThePendingTap() {
            var taps = Taps()
            taps.tap(.command, at: 0)
            taps.detector.reset()
            taps.tap(.command, at: 0.15)
            #expect(taps.fired.isEmpty)
        }

        /// Reset also forgets held modifiers, so the next press still reads as a clean start.
        @Test func resetClearsAHalfHeldPress() {
            var taps = Taps()
            taps.press([.command], at: 0)
            taps.detector.reset()
            taps.tap(.command, at: 0.10)
            taps.tap(.command, at: 0.25)
            #expect(taps.fired == [.command])
        }
    }
}
