import Carbon.HIToolbox
import CoreFoundation
import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension HotKeysSuite {
    @MainActor
    @Suite("Dispatch")
    struct HotKeyDispatchTests {
        nonisolated static let includesShift = [false, true]

        // MARK: Secure Input equivalents

        @Test(arguments: includesShift)
        func ordinaryDictationGetsPressAndRelease(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            try #require(dictation.center.entries[HotKeyAction.dictation.defaultsKey]).tap()
            #expect(dictation.presses == 1)
            #expect(dictation.releases == 1)
        }

        @Test(arguments: includesShift)
        func theEquivalentAnswersOnlyToRightControl(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            let equivalent = try #require(dictation.center.entries[HyperDictation.equivalentID])

            equivalent.tap(ControlSide.left.flags)
            #expect(dictation.presses == 0)
            #expect(dictation.releases == 0)

            equivalent.tap(ControlSide.unknown.flags)
            #expect(dictation.presses == 0)
            #expect(dictation.releases == 0)

            equivalent.tap(ControlSide.right.flags)
            #expect(dictation.presses == 1)
            #expect(dictation.releases == 1)

            equivalent.tap(ControlSide.both.flags)
            #expect(dictation.presses == 2)
            #expect(dictation.releases == 2)
        }

        @Test(arguments: includesShift)
        func aSharedControlCombinationHasOneRegistration(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            #expect(dictation.center.entries.values.count { $0.shortcut == dictation.control } == 1)
        }

        @Test(arguments: includesShift)
        func sharedControlCanRouteHyperToDictation(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            let shared = try #require(dictation.center.entries[HyperDictation.equivalentID])

            shared.tap(ControlSide.left.flags)
            #expect(dictation.paletteToggles == 1)
            #expect(dictation.presses == 0)
            #expect(dictation.releases == 0)

            shared.tap(ControlSide.right.flags)
            #expect(dictation.paletteToggles == 1)
            #expect(dictation.presses == 1)
            #expect(dictation.releases == 1)
        }

        @Test(arguments: includesShift)
        func recordingClearsAHeldHyperPressRoute(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            try #require(dictation.center.entries[HyperDictation.equivalentID]).press(ControlSide.right.flags)
            #expect(dictation.presses == 1)
            dictation.manager.recordingAction = .togglePalette
            dictation.manager.recordingAction = nil
            let resumed = try #require(dictation.center.entries[HyperDictation.equivalentID])
            resumed.tap(ControlSide.left.flags)
            #expect(dictation.presses == 1)
            #expect(dictation.paletteToggles == 1)

            resumed.press(ControlSide.right.flags)
            #expect(dictation.presses == 2)
            #expect(dictation.paletteToggles == 1)
        }

        @Test(arguments: includesShift)
        func leavingSecureInputCancelsAnActiveHoldAndRestoresTheOrdinaryRegistration(
            _ includesShift: Bool
        ) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            try #require(dictation.center.entries[HyperDictation.equivalentID]).press(ControlSide.right.flags)
            let cancellations = dictation.cancellations
            dictation.manager.setSecureInputEquivalents(includesShift: nil)
            #expect(dictation.cancellations == cancellations + 1)
            #expect(dictation.center.entries[HyperDictation.equivalentID] == nil)
            #expect(
                dictation.center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut
                    == dictation.control)
        }

        @Test(arguments: includesShift)
        func unbindingRemovesTheEquivalentAndKeepsTheOrdinaryRegistration(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            dictation.manager.setBinding(nil, for: .dictation)
            #expect(dictation.center.entries[HyperDictation.equivalentID] == nil)
            #expect(
                dictation.center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut
                    == dictation.control)
        }

        @Test(arguments: includesShift)
        func deletingTheOrdinaryBindingKeepsTheHyperEquivalent(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.enterSecureInput()
            dictation.manager.setBinding(.combo(dictation.control), for: .togglePalette)
            dictation.manager.setBinding(nil, for: .togglePalette)
            #expect(dictation.center.entries[HyperDictation.equivalentID]?.shortcut == dictation.control)
            #expect(dictation.center.entries[HotKeyAction.togglePalette.defaultsKey] == nil)
        }

        @Test(arguments: includesShift)
        func sharedControlCanRouteHyperToThePalette(_ includesShift: Bool) throws {
            let dictation = try HyperDictation(includesShift: includesShift)
            dictation.manager.setBinding(.combo(dictation.control), for: .dictation)
            dictation.manager.setBinding(.combo(dictation.hyper), for: .togglePalette)
            dictation.enterSecureInput()
            let id = "secureInputEquivalent." + HotKeyAction.togglePalette.defaultsKey
            let shared = try #require(dictation.center.entries[id])

            shared.tap(ControlSide.left.flags)
            #expect(dictation.presses == 1)
            #expect(dictation.releases == 1)
            #expect(dictation.paletteToggles == 0)

            shared.tap(ControlSide.right.flags)
            #expect(dictation.presses == 1)
            #expect(dictation.releases == 1)
            #expect(dictation.paletteToggles == 1)
        }

        // MARK: Allowance

        nonisolated static let actions: [HotKeyAction] = [
            .command(.aiChat), .customCommand(id: UUID()), .windowCommand(id: .leftHalf),
            .windowLayout(id: UUID()), .windowRoom(id: UUID()), .customWindowSize(id: UUID()),
            .quicklink(id: UUID()), .quickAction(id: UUID()), .appleShortcut(id: UUID()),
            .snippet(id: "sample"), .dictation,
            .extensionCommand(ExtensionCommandID(extensionID: "sample", command: "run"))
        ]

        @Test func hidingEmojiKeepsTheBindingAndFeatureSwitchesOnlyPauseDispatch() throws {
            let scratch = try ScratchDefaults("shortcut-visibility")
            let visibility = VisibilityStore(defaults: scratch.defaults)
            let settings = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            let (manager, center) = Self.manager(on: scratch.defaults)
            let emoji = HotKeyAction.command(.searchEmoji)
            let files = HotKeyAction.command(.searchFiles)
            settings.fileSearchEnabled = true
            manager.allowsAction = { action in
                guard visibility.allowsHotKey(action) else { return false }
                return SetupFeature.owner(of: action)?.needsSetup(settings: settings, visibility: visibility)
                    != true
            }
            manager.activate()
            let binding = HotKeyBinding.combo(Self.hyper(kVK_ANSI_E, includesShift: false))
            var report = SettingsBackup.ApplySummary()
            report.apply(binding, for: emoji, using: manager)
            #expect(report.setup == [.pane(.emoji)])
            manager.setBinding(.combo(Self.hyper(kVK_ANSI_F, includesShift: false)), for: files)
            let entry = CommandCatalog.makeEntry(.searchEmoji)
            visibility.setItemVisible(false, for: entry)
            visibility.setKindEnabled(false, for: .command)
            settings.fileSearchEnabled = false
            manager.applyAllowance()
            #expect(!visibility.isVisible(entry))
            #expect(center.entries[emoji.defaultsKey] != nil)
            #expect(center.entries[files.defaultsKey] == nil)
            #expect(manager.binding(for: files) != nil)
            let feature = try #require(SetupFeature.owner(of: files))
            #expect(feature.needsSetup(settings: settings, visibility: visibility))
            settings.emojiEnabled = false
            settings.fileSearchEnabled = true
            manager.applyAllowance()
            #expect(!feature.needsSetup(settings: settings, visibility: visibility))
            #expect(center.entries[files.defaultsKey] != nil)
            #expect(center.entries[emoji.defaultsKey] == nil)
            #expect(manager.binding(for: emoji) == binding)
            settings.emojiEnabled = true
            manager.applyAllowance()
            #expect(center.entries[emoji.defaultsKey]?.shortcut == binding.shortcut)
            #expect(!visibility.isItemVisible(entry))
        }

        @Test func importedModifierShortcutsShareOnePermissionRequest() throws {
            let scratch = try ScratchDefaults("import-modifier-shortcuts")
            let monitor = ModifierTapMonitor(
                installer: .init(create: { _, _, _ in nil }, enable: { _, _ in }))
            let manager = HotKeyManager(
                defaults: scratch.defaults, center: FakeHotKeyCenter(), modifierTapMonitor: monitor)
            manager.activate()
            var summary = SettingsBackup.ApplySummary()
            summary.apply(.doubleTap(.command), for: .togglePalette, using: manager)
            #expect(monitor.needsAccessibility)
            #expect(summary.setup == [.modifierShortcuts])
            summary.apply(.doubleTap(.shift), for: .command(.searchEmoji), using: manager)
            #expect(summary.setup == [.modifierShortcuts, .pane(.emoji)])
            #expect(monitor.needsAccessibility(for: .doubleTap(.shift)))
            #expect(!monitor.needsAccessibility(for: .combo(Self.combo)))

            var skipped = SettingsBackup.ApplySummary()
            skipped.apply(.doubleTap(.shift), for: .command(.showNotes), using: manager)
            #expect(skipped.conflicts.count == 1)
            #expect(skipped.setup.isEmpty)
            monitor.adoptNeedsAccessibility(false)
            #expect(!monitor.needsAccessibility(for: .doubleTap(.shift)))
        }

        @Test func importReportsAConflictWithoutSuggestingSetupForTheSkippedCommand() throws {
            let scratch = try ScratchDefaults("import-collision")
            let (manager, _) = Self.manager(on: scratch.defaults)
            let binding = HotKeyBinding.combo(Self.hyper(kVK_ANSI_G, includesShift: true))
            let existing = HotKeyAction.command(.searchEmoji)
            manager.setBinding(binding, for: existing)
            var result = SettingsBackup.ApplySummary()
            result.apply(binding, for: .command(.showNotes), using: manager)
            #expect(result.conflicts.count == 1)
            #expect(result.hotkeys == 0)
            #expect(result.setup.isEmpty)
            #expect(manager.binding(for: existing) == binding)
            result.apply(
                .combo(Self.hyper(kVK_ANSI_J, includesShift: true)),
                for: .windowCommand(id: .leftHalf), using: manager)
            #expect(result.hotkeys == 1)
            #expect(result.setup == [.pane(.windowManagement)])
        }

        @Test func applyingAllowanceUnregistersRefusedActionsAndRestoresThemTogether() throws {
            let scratch = try ScratchDefaults("hotkey-allowance")
            let (manager, center) = Self.manager(on: scratch.defaults)
            let actions = Self.actions
            var refused: Set<HotKeyAction> = []
            manager.allowsAction = { !refused.contains($0) }
            manager.activate()
            for (offset, action) in actions.enumerated() {
                let shortcut = KeyShortcut(carbonKeyCode: kVK_F1 + offset, carbonModifiers: cmdKey)
                manager.setBinding(.combo(shortcut), for: action)
            }
            let registeredIDs = Set(actions.map(\.defaultsKey))
            #expect(Set(center.entries.keys) == registeredIDs)
            refused = Set(actions)
            manager.applyAllowance()
            #expect(center.entries.isEmpty)

            let late = HotKeyAction.quicklink(id: UUID())
            refused.insert(late)
            manager.setBinding(
                .combo(KeyShortcut(carbonKeyCode: kVK_ANSI_Q, carbonModifiers: cmdKey)), for: late)
            #expect(center.entries.isEmpty)
            refused = []
            manager.applyAllowance()
            #expect(Set(center.entries.keys) == registeredIDs.union([late.defaultsKey]))
        }

        @Test func aRefusedActionGetsNoSecureInputEquivalentUntilAllowed() throws {
            let scratch = try ScratchDefaults("hotkey-allowance")
            let (manager, center) = Self.manager(on: scratch.defaults)
            let windowCommand = HotKeyAction.windowCommand(id: .leftHalf)
            var refused: Set<HotKeyAction> = []
            manager.allowsAction = { !refused.contains($0) }
            manager.activate()
            manager.setBinding(.combo(Self.hyper(kVK_ANSI_H, includesShift: false)), for: windowCommand)
            refused = [windowCommand]
            manager.applyAllowance()
            manager.setSecureInputEquivalents(includesShift: false)
            let equivalentID = "secureInputEquivalent." + windowCommand.defaultsKey
            #expect(center.entries[equivalentID] == nil)
            refused = []
            manager.applyAllowance()
            #expect(center.entries[equivalentID] != nil)
        }

        @Test func aLoadedManagerRegistersNothing() throws {
            let scratch = try ScratchDefaults("hotkey-allowance")
            Self.storeBindings(for: Self.actions, in: scratch.defaults)
            let (manager, center) = Self.manager(on: scratch.defaults)
            Self.loadWithNoAuthoredItems(manager)
            #expect(center.entries.isEmpty)
        }

        @Test(arguments: [true, false])
        func startupPrunesOnlyTheLibraryThatLoaded(quicklinksAvailable: Bool) throws {
            let scratch = try ScratchDefaults("hotkey-pruning")
            let linkID = UUID()
            let actionID = UUID()
            let link = HotKeyAction.quicklink(id: linkID)
            let action = HotKeyAction.quickAction(id: actionID)
            Self.storeBindings(for: [link, action], in: scratch.defaults)
            let (manager, _) = Self.manager(on: scratch.defaults)
            manager.load(
                customCommandIDs: [], quicklinkIDs: quicklinksAvailable ? [] : nil,
                windowLayoutIDs: [], windowRoomIDs: [], customWindowSizeIDs: [],
                quickActionIDs: quicklinksAvailable ? nil : [])

            let kept = quicklinksAvailable ? action : link
            let removed = quicklinksAvailable ? link : action
            #expect(manager.binding(for: kept) != nil)
            #expect(manager.binding(for: removed) == nil)
            #expect(scratch.defaults.string(forKey: kept.defaultsKey) != nil)
            #expect(scratch.defaults.string(forKey: removed.defaultsKey) == nil)
            #expect(manager.boundQuicklinkIDs == (quicklinksAvailable ? [] : [linkID]))
            #expect(manager.boundQuickActionIDs == (quicklinksAvailable ? [actionID] : []))
        }

        @Test func aSnippetWaitsAtLaunchUntilItsStoreLoads() throws {
            let scratch = try ScratchDefaults("hotkey-allowance")
            let snippet = HotKeyAction.snippet(id: "sample")
            Self.storeBindings(for: [snippet], in: scratch.defaults)
            let (manager, center) = Self.manager(on: scratch.defaults)
            var snippetsLoaded = false
            manager.allowsAction = { $0 != snippet || snippetsLoaded }
            Self.loadWithNoAuthoredItems(manager)
            manager.activate()
            #expect(center.entries[snippet.defaultsKey] == nil)
            snippetsLoaded = true
            manager.applyAllowance()
            #expect(center.entries[snippet.defaultsKey] != nil)
        }

        // MARK: Settings edits in another process

        nonisolated static let combo = KeyShortcut(
            carbonKeyCode: kVK_ANSI_K, carbonModifiers: cmdKey | optionKey)

        @Test func anEditingRoleNeverRegisters() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let (editor, center) = Self.manager(on: scratch.defaults)
            editor.setBinding(.combo(Self.combo), for: .customCommand(id: UUID()))
            #expect(center.entries.isEmpty)
        }

        @Test func theMainAppAdoptsABindingStoredElsewhereOnlyOnReload() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let action = HotKeyAction.customCommand(id: UUID())
            let (editor, _) = Self.manager(on: scratch.defaults)
            editor.setBinding(.combo(Self.combo), for: action)
            let (mainApp, center) = Self.manager(on: scratch.defaults)
            mainApp.activate()
            #expect(center.entries[action.defaultsKey] == nil)
            mainApp.reloadBindings()
            #expect(center.entries[action.defaultsKey] != nil)
        }

        @Test func anEqualReloadChangesNothing() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let (editor, _) = Self.manager(on: scratch.defaults)
            editor.setBinding(.combo(Self.combo), for: .customCommand(id: UUID()))
            let (mainApp, _) = Self.manager(on: scratch.defaults)
            mainApp.activate()
            mainApp.reloadBindings()
            let revision = mainApp.revision
            mainApp.reloadBindings()
            #expect(mainApp.revision == revision)
        }

        @Test func aBindingRemovedElsewhereUnregistersOnReload() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let action = HotKeyAction.customCommand(id: UUID())
            let (editor, _) = Self.manager(on: scratch.defaults)
            editor.setBinding(.combo(Self.combo), for: action)
            let (mainApp, center) = Self.manager(on: scratch.defaults)
            mainApp.activate()
            mainApp.reloadBindings()
            editor.setBinding(nil, for: action)
            mainApp.reloadBindings()
            #expect(center.entries[action.defaultsKey] == nil)
        }

        @Test func anEditingRoleSendsItsEditWithoutWritingTheSharedBinding() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let action = HotKeyAction.customCommand(id: UUID())
            let (editor, _) = Self.manager(on: scratch.defaults)
            var requested: (action: HotKeyAction, binding: HotKeyBinding?)?
            editor.onBindingEdit = { requested = ($0, $1) }
            editor.setBinding(.combo(Self.combo), for: action)
            let edit = try #require(requested)
            #expect(edit.action == action)
            #expect(edit.binding == .combo(Self.combo))
            #expect(scratch.defaults.object(forKey: action.defaultsKey) == nil)
        }

        @Test func theModifierWatchdogKeepsAWorkingListenerAndRetriesAfterAnInterruption() throws {
            var context = CFMachPortContext()
            let port = try #require(CFMachPortCreate(nil, { _, _, _, _ in }, &context, nil))
            var installations = 0
            var enabled = false
            var transitions: [Bool] = []
            let monitor = ModifierTapMonitor(
                installer: .init(
                    create: { _, _, _ in
                        installations += 1
                        return installations == 1 ? port : nil
                    },
                    enable: { _, value in
                        transitions.append(value)
                        enabled = value
                    },
                    isEnabled: { _ in enabled }))
            monitor.update(bound: [.doubleTap(.shift)])
            monitor.healthCheck()
            monitor.healthCheck()
            #expect(installations == 1)
            #expect(transitions == [true])
            #expect(!monitor.needsAccessibility)
            enabled = false
            monitor.healthCheck()
            #expect(transitions == [true, true])
            monitor.update(bound: [])
            #expect(transitions == [true, true, false])
        }

        @Test func removingOneBindingThroughItsOwnerKeepsTheOtherItemsIndex() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let action = HotKeyAction.customCommand(id: UUID())
            let anotherID = UUID()
            var context = CFMachPortContext()
            let privatePort = CFMachPortCreate(nil, { _, _, _, _ in }, &context, nil)
            let port = try #require(privatePort)
            let modifierTapMonitor = ModifierTapMonitor(
                installer: .init(
                    create: { _, _, _ in port }, enable: { _, _ in }))
            let mainApp = HotKeyManager(
                defaults: scratch.defaults, center: FakeHotKeyCenter(), modifierTapMonitor: modifierTapMonitor
            )
            mainApp.activate()
            let (editor, _) = Self.manager(on: scratch.defaults)
            editor.onBindingEdit = { mainApp.setBinding($1, for: $0) }
            editor.setBinding(.combo(Self.combo), for: action)
            mainApp.setBinding(.doubleTap(.shift), for: .customCommand(id: anotherID))
            editor.reloadBindings()
            editor.setBinding(nil, for: action)
            #expect(mainApp.binding(for: action) == nil)
            #expect(mainApp.boundCustomCommandIDs == [anotherID])
        }

        @Test func recordingInSettingsPausesTheMainAppUntilItEnds() throws {
            let scratch = try ScratchDefaults("hotkey-cross-process")
            let (mainApp, center) = Self.manager(on: scratch.defaults)
            mainApp.activate()
            mainApp.isRecordingInSettings = true
            #expect(center.isPaused)
            mainApp.isRecordingInSettings = false
            #expect(!center.isPaused)
        }

        // MARK: Onboarding's conflicts

        nonisolated static let space = KeyShortcut(carbonKeyCode: kVK_Space, carbonModifiers: cmdKey)

        @Test func aCombinationReservedOutsideTinycastConflictsOnlyWhenExternalOwnersCount() throws {
            let scratch = try ScratchDefaults("hotkey-conflicts")
            let (manager, center) = Self.manager(on: scratch.defaults)
            center.reserved = [Self.space]
            let binding = HotKeyBinding.combo(Self.space)
            #expect(
                manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) != nil)
            #expect(manager.conflictOwner(of: binding, excluding: .togglePalette) == nil)
        }

        @Test func aKnownTinycastOwnerTakesPrecedenceOverAReservation() throws {
            let scratch = try ScratchDefaults("hotkey-conflicts")
            let (manager, center) = Self.manager(on: scratch.defaults)
            center.reserved = [Self.space]
            let binding = HotKeyBinding.combo(Self.space)
            manager.setBinding(binding, for: .dictation)
            let owner = manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true)
            #expect(owner == manager.displayName(of: .dictation))
        }

        @Test func aClearedCombinationIsFreeAgain() throws {
            let scratch = try ScratchDefaults("hotkey-conflicts")
            let (manager, center) = Self.manager(on: scratch.defaults)
            center.reserved = [Self.space]
            let binding = HotKeyBinding.combo(Self.space)
            manager.setBinding(binding, for: .dictation)
            manager.setBinding(nil, for: .dictation)
            center.reserved = []
            #expect(
                manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) == nil)
        }

        @Test func onboardingsListenerReportsItsActionUntilCleared() throws {
            let scratch = try ScratchDefaults("hotkey-conflicts")
            let (manager, _) = Self.manager(on: scratch.defaults)
            manager.startListening(for: .togglePalette)
            #expect(manager.recordingAction == .togglePalette)
            manager.recordingAction = nil
            #expect(manager.recordingAction == nil)
        }

        // MARK: Building blocks

        static func manager(on defaults: UserDefaults) -> (HotKeyManager, FakeHotKeyCenter) {
            let center = FakeHotKeyCenter()
            let monitor = ModifierTapMonitor(
                installer: .init(create: { _, _, _ in nil }, enable: { _, _ in }))
            return (HotKeyManager(defaults: defaults, center: center, modifierTapMonitor: monitor), center)
        }

        static func hyper(_ keyCode: Int, includesShift: Bool) -> KeyShortcut {
            let chord = KeyShortcut.hyperChord(includesShift: includesShift)
            return KeyShortcut(
                carbonKeyCode: keyCode, carbonModifiers: KeyShortcut.carbonModifiers(from: chord))
        }

        static func storeBindings(for actions: [HotKeyAction], in defaults: UserDefaults) {
            let (editor, _) = manager(on: defaults)
            for (offset, action) in actions.enumerated() {
                editor.setBinding(
                    .combo(KeyShortcut(carbonKeyCode: kVK_F1 + offset, carbonModifiers: cmdKey)), for: action)
            }
        }

        static func loadWithNoAuthoredItems(_ manager: HotKeyManager) {
            manager.load(
                customCommandIDs: [], quicklinkIDs: [], windowLayoutIDs: [], windowRoomIDs: [],
                customWindowSizeIDs: [], quickActionIDs: [])
        }
    }
}

/// The side bits Quartz sets beside `maskControl`: `NX_DEVICELCTLKEYMASK` and `NX_DEVICERCTLKEYMASK`.
private enum ControlSide: UInt64 {
    case unknown = 0
    case left = 0x1
    case right = 0x2000
    case both = 0x2001

    var flags: UInt64 { CGEventFlags.maskControl.rawValue | rawValue }
}

@MainActor
final class HyperDictation {
    static let equivalentID = "secureInputEquivalent." + HotKeyAction.dictation.defaultsKey

    let includesShift: Bool
    let hyper: KeyShortcut
    let control = KeyShortcut(carbonKeyCode: kVK_ANSI_G, carbonModifiers: controlKey)
    let center: FakeHotKeyCenter
    let manager: HotKeyManager
    private(set) var presses = 0
    private(set) var releases = 0
    private(set) var cancellations = 0
    private(set) var paletteToggles = 0
    private let scratch: ScratchDefaults

    init(includesShift: Bool) throws {
        self.includesShift = includesShift
        hyper = HotKeysSuite.HotKeyDispatchTests.hyper(kVK_ANSI_G, includesShift: includesShift)
        scratch = try ScratchDefaults("hotkey-dispatch")
        (manager, center) = HotKeysSuite.HotKeyDispatchTests.manager(on: scratch.defaults)
        manager.activate()
        manager.onDictationPressed = { [weak self] in self?.presses += 1 }
        manager.onDictationReleased = { [weak self] in self?.releases += 1 }
        manager.onDictationCancelled = { [weak self] in self?.cancellations += 1 }
        manager.onTogglePalette = { [weak self] in self?.paletteToggles += 1 }
        manager.dictationEnabled = true
        manager.dictationHoldToTalk = true
        manager.setBinding(.combo(hyper), for: .dictation)
    }

    func enterSecureInput() {
        manager.setSecureInputEquivalents(includesShift: includesShift)
    }
}

@MainActor
final class FakeHotKeyCenter: HotKeyRegistering {
    struct Entry {
        let shortcut: KeyShortcut
        let onKeyDown: (UInt64) -> Void
        let onKeyUp: (() -> Void)?

        func press(_ flags: UInt64 = 0) { onKeyDown(flags) }

        func tap(_ flags: UInt64 = 0) {
            onKeyDown(flags)
            onKeyUp?()
        }
    }

    var isPaused = false
    var reserved: Set<KeyShortcut> = []
    private(set) var entries: [String: Entry] = [:]

    func register(
        id: String, shortcut: KeyShortcut, onKeyDown: @escaping (UInt64) -> Void, onKeyUp: (() -> Void)?
    ) {
        entries[id] = Entry(shortcut: shortcut, onKeyDown: onKeyDown, onKeyUp: onKeyUp)
    }

    func unregister(id: String) {
        entries[id] = nil
    }

    func isReservedOutsideApp(_ shortcut: KeyShortcut) -> Bool {
        reserved.contains(shortcut)
    }
}
