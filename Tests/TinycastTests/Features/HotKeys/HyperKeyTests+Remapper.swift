import Foundation
import Testing

@testable import Tinycast

extension HotKeysSuite.HyperKeyTests {
    // MARK: Lifecycle

    @Test func enablingKeepsUnrelatedMappingsAndJournalsRecovery() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherTool]
        #expect(remapping.remapper.apply(Self.toF18) == .changed)
        #expect(remapping.hardware.mappings[1] == [Self.otherTool, Self.toF18])
        #expect(remapping.journal != nil)
    }

    @Test func applyingTheSameRouteAgainWritesNothing() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        let writes = remapping.hardware.writeCount
        #expect(remapping.remapper.apply(Self.toF18) == .unchanged)
        #expect(remapping.hardware.writeCount == writes)
    }

    @Test func hotPlugRemapsANewKeyboardBeforeForwardingRetries() throws {
        let remapping = try Remapping()
        let hardware = remapping.hardware
        remapping.remapper.apply(Self.toF18)
        var remappedWhenNotified = false
        remapping.remapper.onKeyboardConnected = {
            remappedWhenNotified = hardware.mappings[2] == [Self.toF18]
        }
        hardware.connect(2)
        #expect(hardware.mappings[2] == [Self.toF18])
        #expect(remappedWhenNotified)
        #expect(remapping.remapper.overriddenKeyboardNames.isEmpty)
    }

    @Test func anotherAppsMappingOfTheKeyIsATakeover() throws {
        let remapping = try Remapping.onTwoKeyboards()
        remapping.hardware.mappings[2] = [
            HIDKeyMapping(source: HIDKeyMapping.capsLock, destination: 0x7_0000_006F)
        ]
        #expect(remapping.remapper.overriddenKeyboardNames == ["External"])
    }

    @Test func repairRestoresALostMappingThenWritesNothing() throws {
        let remapping = try Remapping.onTwoKeyboards()
        remapping.hardware.mappings[2] = []
        #expect(remapping.remapper.repair() == .changed)
        #expect(remapping.hardware.mappings[2] == [Self.toF18])
        #expect(remapping.remapper.repair() == .unchanged)
    }

    @Test func switchingRoutesReachesEveryKeyboard() throws {
        let remapping = try Remapping.onTwoKeyboards()
        #expect(remapping.remapper.apply(Self.toRightControl) == .changed)
        #expect(remapping.hardware.mappings.count == 2)
        #expect(
            remapping.hardware.mappings.values.allSatisfy {
                $0.contains(Self.toRightControl) && !$0.contains(Self.toF18)
            })
    }

    @Test func cleanupKeepsUnrelatedMappingsAndDropsTheJournal() throws {
        let remapping = try Remapping.onTwoKeyboards()
        #expect(remapping.remapper.apply(nil) == .changed)
        #expect(remapping.hardware.mappings[1] == [Self.otherTool])
        #expect(remapping.hardware.mappings[2] == [])
        #expect(remapping.journal == nil)
    }

    // MARK: Failures

    @Test func aLostMappingThatCannotBeRepairedFailsThenRecovers() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        remapping.hardware.mappings[1] = []
        remapping.hardware.rejected = [1]
        #expect(remapping.remapper.repair() == .failed)
        remapping.hardware.rejected = []
        #expect(remapping.remapper.repair() == .changed)
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
    }

    @Test func aRejectedWriteFailsAndTheSameRouteRetries() throws {
        let remapping = try Remapping()
        remapping.hardware.rejected = [1]
        #expect(remapping.remapper.apply(Self.toF18) == .failed)
        remapping.hardware.rejected = []
        #expect(remapping.remapper.apply(Self.toF18) == .changed)
    }

    @Test func anUnconfirmedInstallKeepsTheRouteAndCanBeRepaired() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherCapsLock]
        remapping.hardware.ignored = [1]
        #expect(remapping.remapper.apply(Self.toF18) == .unconfirmed)
        #expect(remapping.remapper.remappedKeyboardNames == [])
        #expect(remapping.hardware.mappings[1] == [Self.otherCapsLock])
        #expect(remapping.remapper.repair() == .unconfirmed)
        #expect(remapping.journal != nil)

        remapping.hardware.ignored = []
        remapping.remapper.retryUnconfirmed()
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
        #expect(remapping.remapper.apply(nil) == .changed)
        #expect(remapping.hardware.mappings[1] == [Self.otherCapsLock])
        #expect(remapping.journal == nil)
    }

    @Test(arguments: [toF18, toRightControl], [false, true])
    func aLateInstallRestoresTheOriginalOnDisable(_ route: HIDKeyMapping, _ hasOriginal: Bool) throws {
        let setup = try TwoProcesses()
        let original = hasOriginal ? [Self.otherTool, Self.otherCapsLock] : [Self.otherTool]
        setup.hardware.mappings[1] = original
        setup.hardware.ignored = [1]
        try #require(setup.ownerLock.acquire())
        #expect(setup.owner.apply(route) == .unconfirmed)
        #expect(setup.journal != nil)
        #expect(setup.owner.remappedKeyboardNames == [])

        setup.hardware.ignored = []
        setup.hardware.mappings[1] = [Self.otherTool, route]
        #expect(setup.owner.remappedKeyboardNames == ["Built-in"])
        setup.owner.retryUnconfirmed()
        #expect(setup.hardware.writeCount == 1)
        #expect(setup.owner.apply(nil) == .changed)
        #expect(setup.hardware.mappings[1] == original)
        #expect(setup.journal == nil)
    }

    @Test func aLateInstallIsRecoverableAfterRelaunch() throws {
        let setup = try TwoProcesses()
        setup.hardware.mappings[1] = [Self.otherCapsLock]
        setup.hardware.ignored = [1]
        try #require(setup.ownerLock.acquire())
        #expect(setup.owner.apply(Self.toF18) == .unconfirmed)
        setup.ownerLock.release()

        setup.hardware.ignored = []
        setup.hardware.mappings[1] = [Self.toF18]
        setup.makeWaitingRemapper().clearLeftovers()
        #expect(setup.hardware.mappings[1] == [Self.otherCapsLock])
        #expect(setup.journal == nil)
    }

    @Test func aDelayedRetryLeavesAnotherAppsReplacementAlone() throws {
        let remapping = try Remapping()
        remapping.hardware.ignored = [1]
        #expect(remapping.remapper.apply(Self.toF18) == .unconfirmed)
        remapping.hardware.ignored = []
        remapping.hardware.mappings[1] = [Self.otherCapsLock]
        remapping.remapper.retryUnconfirmed()
        #expect(remapping.hardware.writeCount == 1)
        #expect(remapping.remapper.overriddenKeyboardNames == ["Built-in"])
        remapping.remapper.apply(nil)
        #expect(remapping.hardware.mappings[1] == [Self.otherCapsLock])
    }

    @Test(arguments: [toF18, toRightControl])
    func anUnconfirmedRouteChangeCanRecoverEitherRoute(_ eventual: HIDKeyMapping) throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherCapsLock, Self.otherTool]
        #expect(remapping.remapper.apply(Self.toF18) == .changed)
        remapping.hardware.ignored = [1]
        #expect(remapping.remapper.apply(Self.toRightControl) == .unconfirmed)
        #expect(remapping.hardware.mappings[1] == [Self.otherTool, Self.toF18])
        #expect(remapping.remapper.overriddenKeyboardNames.isEmpty)

        remapping.hardware.ignored = []
        remapping.hardware.mappings[1] = [Self.otherTool, eventual]
        remapping.relaunch().clearLeftovers()
        #expect(remapping.hardware.mappings[1] == [Self.otherTool, Self.otherCapsLock])
        #expect(remapping.journal == nil)
    }

    @Test func anAcknowledgedCleanupThatDidNothingKeepsRecovery() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherCapsLock]
        #expect(remapping.remapper.apply(Self.toF18) == .changed)
        remapping.hardware.ignored = [1]
        #expect(remapping.remapper.apply(nil) == .failed)
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
        #expect(remapping.journal != nil)

        remapping.hardware.ignored = []
        remapping.relaunch().clearLeftovers()
        #expect(remapping.hardware.mappings[1] == [Self.otherCapsLock])
        #expect(remapping.journal == nil)
    }

    @Test func onlyAConnectedKeyboardNeedingARemapCanReportAMissingMapping() throws {
        let remapping = try Remapping()
        #expect(remapping.remapper.remappedKeyboardNames == nil)
        remapping.hardware.devices = []
        #expect(remapping.remapper.apply(Self.toF18) == .unchanged)
        #expect(remapping.remapper.remappedKeyboardNames == nil)

        remapping.hardware.ignored = [2]
        remapping.hardware.connect(2)
        #expect(remapping.remapper.remappedKeyboardNames == [])
        remapping.hardware.ignored = []
        #expect(remapping.remapper.repair() == .changed)
        #expect(remapping.remapper.remappedKeyboardNames == ["External"])
    }

    @Test func aKeyboardThatRefusesIsSkippedAndPartialSuccessCleansUp() throws {
        let remapping = try Remapping()
        remapping.hardware.connect(2)
        remapping.hardware.rejected = [2]
        #expect(remapping.remapper.apply(Self.toF18) == .changed)
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
        #expect(remapping.hardware.mappings[2] == nil)
        #expect(remapping.remapper.apply(nil) == .changed)
        #expect(remapping.hardware.mappings[1] == [])
        #expect(remapping.journal == nil)
    }

    @Test func aRefusalDoesNotCancelAnUnconfirmedWriteOnAnotherKeyboard() throws {
        let remapping = try Remapping()
        remapping.hardware.connect(2)
        remapping.hardware.ignored = [1]
        remapping.hardware.rejected = [2]
        #expect(remapping.remapper.apply(Self.toF18) == .unconfirmed)
        #expect(remapping.remapper.remappedKeyboardNames == [])

        remapping.hardware.rejected = []
        remapping.remapper.retryUnconfirmed()
        #expect(remapping.hardware.writeCount == 3)
        #expect(remapping.hardware.mappings[2] == nil)
        #expect(remapping.remapper.repair() == .changed)
        #expect(remapping.remapper.repair() == .unchanged)
        #expect(remapping.remapper.remappedKeyboardNames == ["External"])
    }

    @Test func aRejectedCleanupKeepsRecoveryForTheNextLaunch() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        remapping.hardware.rejected = [1]
        #expect(remapping.remapper.apply(nil) == .failed)
        #expect(remapping.journal != nil)
        remapping.hardware.rejected = []
        remapping.relaunch().clearLeftovers()
        #expect(remapping.hardware.mappings[1] == [])
        #expect(remapping.journal == nil)
    }

    @Test func aMissingHIDInterfaceReportsFailure() throws {
        let remapping = try Remapping()
        remapping.hardware.isAvailable = false
        #expect(remapping.remapper.apply(Self.toF18) == .failed)
    }

    @Test func withNoKeyboardYetTheFirstToConnectGetsTheRemap() throws {
        let remapping = try Remapping()
        remapping.hardware.devices = []
        #expect(remapping.remapper.apply(Self.toF18) == .unchanged)
        remapping.hardware.connect(1)
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
    }

    @Test func aRejectedHotPlugWriteLeavesTheOtherKeyboardsRemapped() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        remapping.hardware.rejected = [2]
        remapping.hardware.connect(2)
        #expect(remapping.remapper.mapping == Self.toF18)
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
        #expect(remapping.hardware.mappings[2] == nil)
    }

    // MARK: What was there before

    @Test func disablingRestoresADisplacedCapsLockMappingAcrossARouteSwitch() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherCapsLock, Self.otherTool]
        remapping.remapper.apply(Self.toF18)
        remapping.remapper.apply(Self.toRightControl)
        #expect(remapping.remapper.apply(nil) == .changed)
        #expect(Set(remapping.hardware.mappings[1] ?? []) == [Self.otherCapsLock, Self.otherTool])
    }

    @Test func crashRecoveryRestoresADisplacedCapsLockMapping() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.otherCapsLock, Self.otherTool]
        remapping.remapper.apply(Self.toF18)
        remapping.relaunch().clearLeftovers()
        #expect(Set(remapping.hardware.mappings[1] ?? []) == [Self.otherCapsLock, Self.otherTool])
    }

    @Test func anIdenticalPreExistingMappingIsNeverOwned() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.toF18, Self.otherTool]
        remapping.remapper.apply(Self.toF18)
        remapping.remapper.apply(nil)
        #expect(remapping.hardware.mappings[1] == [Self.toF18, Self.otherTool])
    }

    @Test func anotherToolsHyperMappingIsRestored() throws {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [Self.toF18, Self.otherTool]
        remapping.remapper.apply(Self.toRightControl)
        remapping.remapper.apply(nil)
        #expect(Set(remapping.hardware.mappings[1] ?? []) == [Self.toF18, Self.otherTool])
    }

    @Test func cleanupKeepsAnotherToolsLaterReplacement() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        remapping.hardware.mappings[1] = [Self.otherCapsLock, Self.otherTool]
        remapping.remapper.apply(nil)
        #expect(remapping.hardware.mappings[1] == [Self.otherCapsLock, Self.otherTool])
    }

    @Test(arguments: [toF18, toRightControl])
    func aCrashDuringARouteChangeRecoversEitherSide(_ installed: HIDKeyMapping) throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        var journal: Data?
        remapping.hardware.beforeWrite = { journal = remapping.journal }
        remapping.remapper.apply(Self.toRightControl)
        remapping.hardware.beforeWrite = nil
        let routeChange = try #require(journal)
        remapping.scratch.defaults.set(routeChange, forKey: Remapping.journalKey)
        remapping.hardware.mappings[1] = [installed, Self.otherTool]
        remapping.relaunch().clearLeftovers()
        #expect(remapping.hardware.mappings[1] == [Self.otherTool])
    }

    @Test func aDisconnectedKeyboardKeepsRecoveryPendingUntilItReconnects() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        remapping.hardware.devices = []
        #expect(remapping.remapper.apply(nil) == .failed)
        #expect(remapping.journal != nil)
        remapping.hardware.connect(1)
        #expect(remapping.hardware.mappings[1] == [])
        #expect(remapping.journal == nil)
    }

    @Test func recoveryFromAnotherBootCannotClaimAReusedRegistryID() throws {
        let remapping = try Remapping()
        remapping.remapper.apply(Self.toF18)
        let journal = try JSONSerialization.jsonObject(with: try #require(remapping.journal))
        var recovery = try #require(journal as? [String: Any])
        recovery["bootSessionID"] = "previous-boot"
        remapping.scratch.defaults.set(
            try JSONSerialization.data(withJSONObject: recovery), forKey: Remapping.journalKey)
        remapping.relaunch().clearLeftovers()
        #expect(remapping.hardware.mappings[1] == [Self.toF18])
    }

    // MARK: Two processes

    @Test func aWaitingProcessLeavesALiveOwnersMappingAlone() throws {
        let processes = try TwoProcesses()
        #expect(processes.ownerLock.acquire())
        #expect(processes.owner.apply(Self.toF18) == .changed)
        let waiting = processes.makeWaitingRemapper()
        let journal = processes.journal
        let writes = processes.hardware.writeCount
        waiting.clearLeftovers()
        #expect(processes.hardware.mappings[1] == [Self.toF18])
        #expect(!processes.waitingLock.acquire())
        #expect(waiting.apply(nil) == .failed)
        #expect(processes.hardware.writeCount == writes)
        #expect(processes.journal == journal)
        #expect(processes.ownerLock.isHeld)
        #expect(!processes.waitingLock.isHeld)
    }

    @Test func recoveryReloadsAJournalChangedWhileWaitingThenReleasesOwnership() throws {
        let processes = try TwoProcesses()
        #expect(processes.ownerLock.acquire())
        processes.hardware.mappings[1] = [Self.otherCapsLock, Self.otherTool]
        processes.owner.apply(Self.toF18)
        let waiting = processes.makeWaitingRemapper()
        waiting.clearLeftovers()
        processes.owner.apply(Self.toRightControl)
        processes.ownerLock.release()
        waiting.clearLeftovers()
        #expect(processes.hardware.mappings[1] == [Self.otherTool, Self.otherCapsLock])
        #expect(processes.journal == nil)
        #expect(!processes.waitingLock.isHeld)
        #expect(processes.ownerLock.acquire())
    }

    @Test func reconnectCleanupWaitsForOwnershipToBeFree() throws {
        let processes = try TwoProcesses()
        processes.ownerLock.acquire()
        processes.owner.apply(Self.toF18)
        processes.hardware.devices = []
        #expect(processes.owner.apply(nil) == .failed)
        processes.ownerLock.release()
        #expect(processes.waitingLock.acquire())
        let journal = processes.journal
        let writes = processes.hardware.writeCount
        processes.hardware.connect(1)
        #expect(processes.hardware.writeCount == writes)
        #expect(processes.journal == journal)
        processes.waitingLock.release()
        processes.hardware.devices = []
        processes.hardware.connect(1)
        #expect(processes.hardware.mappings[1] == [])
        #expect(processes.journal == nil)
        #expect(!processes.ownerLock.isHeld)
        #expect(processes.waitingLock.acquire())
    }

    @Test func theNextOwnerInstallsItsOwnRouteAfterACleanTeardown() throws {
        let processes = try TwoProcesses()
        let waiting = processes.makeWaitingRemapper()
        processes.ownerLock.acquire()
        processes.owner.apply(Self.toF18)
        waiting.clearLeftovers()
        processes.owner.apply(nil)
        processes.ownerLock.release()
        #expect(processes.waitingLock.acquire())
        #expect(waiting.apply(Self.toRightControl) == .changed)
        #expect(processes.hardware.mappings[1] == [Self.toRightControl])
        #expect(processes.waitingLock.isHeld)
        #expect(!processes.ownerLock.acquire())
    }

    @Test func anIdleTeardownWithNoJournalSkipsTheLock() throws {
        let processes = try TwoProcesses()
        let idle = processes.makeWaitingRemapper()
        processes.ownerLock.acquire()
        #expect(idle.apply(nil) == .unchanged)
        #expect(!processes.waitingLock.isHeld)
    }
}

@MainActor
private struct Remapping {
    static let journalKey = "hyperKeyKeyboardMappings"

    let scratch: ScratchDefaults
    let hardware = FakeKeyboardHardware()
    let remapper: KeyboardRemapper<FakeKeyboardHardware.Client>

    init() throws {
        scratch = try ScratchDefaults("hyper-key")
        remapper = hardware.remapper(defaults: scratch.defaults)
    }

    static func onTwoKeyboards() throws -> Remapping {
        let remapping = try Remapping()
        remapping.hardware.mappings[1] = [HotKeysSuite.HyperKeyTests.otherTool]
        remapping.remapper.apply(HotKeysSuite.HyperKeyTests.toF18)
        remapping.hardware.connect(2)
        return remapping
    }

    var journal: Data? { scratch.defaults.data(forKey: Self.journalKey) }

    func relaunch() -> KeyboardRemapper<FakeKeyboardHardware.Client> {
        hardware.remapper(defaults: scratch.defaults)
    }
}

@MainActor
private struct TwoProcesses {
    let scratch: ScratchDefaults
    let directory: ScratchDirectory
    let hardware = FakeKeyboardHardware()
    let ownerLock: RemapInstanceLock
    let waitingLock: RemapInstanceLock
    let owner: KeyboardRemapper<FakeKeyboardHardware.Client>

    init() throws {
        scratch = try ScratchDefaults("hyper-key-ownership")
        directory = try ScratchDirectory("hyper-key-ownership")
        let url = directory.url.appending(path: "hyper.lock")
        ownerLock = RemapInstanceLock(url: url)
        waitingLock = RemapInstanceLock(url: url)
        owner = hardware.remapper(defaults: scratch.defaults, lock: ownerLock)
    }

    func makeWaitingRemapper() -> KeyboardRemapper<FakeKeyboardHardware.Client> {
        hardware.remapper(defaults: scratch.defaults, lock: waitingLock)
    }

    var journal: Data? { scratch.defaults.data(forKey: Remapping.journalKey) }
}

@MainActor
final class FakeKeyboardHardware {
    struct Keyboard: RemappableKeyboard {
        let registryID: UInt64
        let name: String
    }

    @MainActor
    final class Client: KeyboardMappingSystem {
        var onKeyboardConnected: ((Keyboard) -> Void)?
        private let hardware: FakeKeyboardHardware

        init(hardware: FakeKeyboardHardware) {
            self.hardware = hardware
        }

        var keyboards: [Keyboard] { hardware.devices }

        func keyMappings(of keyboard: Keyboard) -> [HIDKeyMapping] {
            hardware.mappings[keyboard.registryID] ?? []
        }

        func setKeyMappings(_ mappings: [HIDKeyMapping], on keyboard: Keyboard) -> Bool {
            hardware.write(mappings, to: keyboard)
        }

        func watchConnections() {
            hardware.watchers.append { [weak self] in self }
        }
    }

    var isAvailable = true
    var devices = [Keyboard(registryID: 1, name: "Built-in")]
    var mappings: [UInt64: [HIDKeyMapping]] = [:]
    var rejected: Set<UInt64> = []
    var ignored: Set<UInt64> = []
    var beforeWrite: (() -> Void)?
    private(set) var writeCount = 0
    private var watchers: [() -> Client?] = []

    func remapper(defaults: UserDefaults, lock: RemapInstanceLock? = nil) -> KeyboardRemapper<Client> {
        KeyboardRemapper(defaults: defaults, instanceLock: lock) { [self] in
            isAvailable ? Client(hardware: self) : nil
        }
    }

    func connect(_ registryID: UInt64) {
        let keyboard = Keyboard(registryID: registryID, name: "External")
        devices.append(keyboard)
        for watcher in watchers { watcher()?.onKeyboardConnected?(keyboard) }
    }

    private func write(_ mappings: [HIDKeyMapping], to keyboard: Keyboard) -> Bool {
        beforeWrite?()
        writeCount += 1
        guard !rejected.contains(keyboard.registryID) else { return false }
        if ignored.contains(keyboard.registryID) { return true }
        self.mappings[keyboard.registryID] = mappings
        return true
    }
}
