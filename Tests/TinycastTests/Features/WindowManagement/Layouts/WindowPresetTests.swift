import Carbon.HIToolbox
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Presets")
    struct WindowPresetTests {
        static let ownChord = combo(kVK_ANSI_L, controlKey | optionKey | cmdKey)
        static let unrelatedChord = combo(kVK_ANSI_H, controlKey | optionKey | cmdKey)

        static func combo(_ keyCode: Int, _ modifiers: Int) -> HotKeyBinding {
            .combo(KeyShortcut(carbonKeyCode: keyCode, carbonModifiers: modifiers))
        }

        // MARK: The tables

        @Test(arguments: WindowShortcutPreset.allCases)
        func aPresetBindsDistinctKeysTheRecorderWouldAccept(_ preset: WindowShortcutPreset) {
            let bindings = preset.bindings
            #expect(!bindings.isEmpty)
            #expect(Set(bindings.values).count == bindings.count, "no key goes to two commands")
            for (id, binding) in bindings {
                let modifiers = binding.shortcut?.carbonModifiers ?? 0
                #expect(modifiers & (cmdKey | optionKey | controlKey) != 0, "\(id) has a modifier")
            }
        }

        @Test func rectanglesLeftHalfIsControlOptionLeft() {
            #expect(
                WindowShortcutPreset.rectangle.bindings[.leftHalf]
                    == Self.combo(kVK_LeftArrow, controlKey | optionKey))
        }

        @Test func spectaclesUndoIsOptionCommandZ() {
            #expect(
                WindowShortcutPreset.spectacle.bindings[.restore]
                    == Self.combo(kVK_ANSI_Z, optionKey | cmdKey))
        }

        // MARK: Applying one

        @Test func onNothingBoundEveryEntryAssignsWithoutConfirming() {
            let plan = WindowShortcutPresetPlan(preset: .rectangle, current: [:])
            #expect(plan.assignments == WindowShortcutPreset.rectangle.bindings)
            #expect(plan.displaced.isEmpty)
            #expect(plan.overwritten.isEmpty)
        }

        @Test func applyingTwiceHasNothingToDo() {
            let plan = WindowShortcutPresetPlan(
                preset: .spectacle, current: WindowShortcutPreset.spectacle.bindings)
            #expect(plan.assignments.isEmpty)
            #expect(plan.overwritten.isEmpty)
        }

        @Test func onlyADifferingUserKeyIsReplacedAndConfirmed() throws {
            let preset = WindowShortcutPreset.rectangle.bindings
            let current = [
                WindowCommand.ID.leftHalf: Self.ownChord, .rightHalf: try #require(preset[.rightHalf])
            ]
            let plan = WindowShortcutPresetPlan(preset: .rectangle, current: current)
            #expect(plan.assignments[.leftHalf] == preset[.leftHalf])
            #expect(plan.assignments[.rightHalf] == nil, "a matching key is left alone")
            #expect(plan.overwritten == [.leftHalf])
        }

        @Test func aCommandHoldingAPresetKeyIsDisplacedAndConfirmed() throws {
            let preset = WindowShortcutPreset.spectacle.bindings
            #expect(preset[.moveLeft] == nil, "Spectacle leaves Move Left unbound")
            let current = [WindowCommand.ID.moveLeft: try #require(preset[.leftHalf])]
            let plan = WindowShortcutPresetPlan(preset: .spectacle, current: current)
            #expect(plan.displaced == [.moveLeft])
            #expect(plan.overwritten == [.moveLeft])
        }

        @Test func anUnrelatedKeyOutsideThePresetIsUntouched() {
            let plan = WindowShortcutPresetPlan(preset: .spectacle, current: [.moveLeft: Self.unrelatedChord])
            #expect(plan.displaced.isEmpty)
            #expect(plan.overwritten.isEmpty)
            #expect(plan.assignments[.moveLeft] == nil)
        }

        // MARK: Recognising one

        @Test func nothingBoundMatchesNoPreset() {
            #expect(WindowShortcutPreset.matching([:]) == nil)
        }

        @Test func aFullApplyMatchesEvenWithACommandOutsideThePreset() {
            var bindings = WindowShortcutPreset.rectangle.bindings
            #expect(WindowShortcutPreset.matching(bindings) == .rectangle)
            bindings[.moveLeft] = Self.unrelatedChord
            #expect(WindowShortcutPreset.matching(bindings) == .rectangle)
        }

        @Test(arguments: [ownChord, nil] as [HotKeyBinding?])
        func oneChangedOrClearedKeyBreaksTheMatch(_ replacement: HotKeyBinding?) {
            var bindings = WindowShortcutPreset.rectangle.bindings
            bindings[.leftHalf] = replacement
            #expect(WindowShortcutPreset.matching(bindings) == nil)
        }
    }
}
