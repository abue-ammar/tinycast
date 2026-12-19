import Foundation
import Testing

@testable import Tinycast

extension DictationSuite {
    @MainActor
    @Suite("Volume", .timeLimit(.minutes(1)))
    struct DictationVolumeTests {
        @MainActor
        final class Device {
            let uid: String
            var volume: Float
            var isConnected = true
            var failsNextWrite = false
            var onRead: (() -> Void)?
            var onWrite: (() -> Void)?
            private(set) var writes: [Float] = []
            private(set) var snapshots: [DictationVolumeSnapshot] = []
            private(set) var unprotectedWrites = 0

            init(uid: String = "speakers", volume: Float = 0.5) {
                self.uid = uid
                self.volume = volume
            }

            func output(recordedAt fileURL: URL) -> DictationAudioDucker.Output {
                DictationAudioDucker.Output(
                    deviceUID: uid,
                    read: {
                        self.onRead?()
                        return self.volume
                    },
                    write: { value in
                        if self.failsNextWrite {
                            self.failsNextWrite = false
                            throw CocoaError(.fileWriteUnknown)
                        }
                        self.record(value, against: fileURL)
                    })
            }

            private func record(_ value: Float, against fileURL: URL) {
                let snapshot = (try? Data(contentsOf: fileURL)).flatMap {
                    try? JSONDecoder().decode(DictationVolumeSnapshot.self, from: $0)
                }
                if let snapshot, snapshot.deviceUID == uid, snapshot.matches(volume) {
                    snapshots.append(snapshot)
                } else {
                    unprotectedWrites += 1
                }
                volume = value
                writes.append(value)
                onWrite?()
            }
        }

        enum CrashPoint: CaseIterable {
            case beforeTheWrite, afterTheWrite
        }

        private let scratch: ScratchDirectory
        private let fileURL: URL
        private let speakers = Device()
        private let duckedSnapshot = DictationVolumeSnapshot(
            deviceUID: "speakers", original: 0.5, lastSet: 0.05)

        init() throws {
            scratch = try ScratchDirectory("dictation-volume")
            fileURL = scratch.url.appending(path: "volume.json")
        }

        private func makeDucker(at fileURL: URL? = nil) -> DictationAudioDucker {
            let speakers = speakers
            let fileURL = fileURL ?? self.fileURL
            return DictationAudioDucker(
                fileURL: fileURL, fadeStepDuration: .zero,
                defaultOutput: { speakers.output(recordedAt: fileURL) },
                resolveOutput: { uid in uid == speakers.uid ? speakers.output(recordedAt: fileURL) : nil })
        }

        private func save(_ snapshot: DictationVolumeSnapshot) throws {
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        }

        private var hasSnapshot: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

        // MARK: Ducking

        @Test func anOrdinaryLaunchLeavesTheVolumeAlone() async {
            let ducker = makeDucker()
            ducker.recover()
            await ducker.waitForTransition()
            #expect(speakers.writes.isEmpty)
        }

        @Test func duckingFadesToATenthOfTheVolumeThroughRecoverableSteps() async {
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.05) < 0.001)
            #expect(!speakers.snapshots.isEmpty)
            #expect(speakers.unprotectedWrites == 0)
        }

        @Test func finishingRestoresTheVolumeAndClearsRecovery() async {
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            ducker.end()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.5) < 0.001)
            #expect(!hasSnapshot)
            #expect(speakers.unprotectedWrites == 0)
        }

        @Test(arguments: CrashPoint.allCases)
        func aCrashAtAnyFadeStepRestoresTheOriginalVolume(_ crash: CrashPoint) async throws {
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            let steps = speakers.snapshots
            try #require(!steps.isEmpty)
            for (index, step) in steps.enumerated() {
                try save(step)
                let previous = try #require(step.previous, "step \(index) keeps the pre-write volume")
                speakers.volume = crash == .beforeTheWrite ? previous : step.lastSet
                let relaunched = makeDucker()
                relaunched.recover()
                await relaunched.waitForTransition()
                #expect(abs(speakers.volume - step.original) < 0.001, "step \(index)")
                #expect(!hasSnapshot, "step \(index) clears its snapshot")
            }
            #expect(speakers.unprotectedWrites == 0)
        }

        // MARK: The user's own changes

        @Test func finishingRespectsAUserVolumeChange() async {
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            speakers.volume = 0.8
            ducker.end()
            await ducker.waitForTransition()
            #expect(speakers.volume == 0.8)
        }

        @Test func relaunchRespectsAUserVolumeChangeAndRetiresRecovery() async throws {
            speakers.volume = 0.8
            try save(duckedSnapshot)
            let ducker = makeDucker()
            ducker.recover()
            await ducker.waitForTransition()
            #expect(speakers.volume == 0.8)
            #expect(!hasSnapshot)
        }

        @Test func aUserChangeWhileSavingIsNotOverwritten() async {
            let fileURL = fileURL
            speakers.onRead = { [weak speakers] in
                if FileManager.default.fileExists(atPath: fileURL.path) { speakers?.volume = 0.8 }
            }
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            #expect(speakers.volume == 0.8)
        }

        // MARK: Interruptions

        @Test func quittingDuringAFadeRestoresAtOnceWithoutRecreatingTheSnapshot() async {
            let (writes, written) = AsyncStream.makeStream(of: Void.self)
            speakers.onWrite = { written.yield() }
            let ducker = makeDucker()
            ducker.begin()
            var iterator = writes.makeAsyncIterator()
            await iterator.next()
            ducker.restoreImmediately()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.5) < 0.001)
            #expect(!hasSnapshot)
            #expect(speakers.unprotectedWrites == 0)
        }

        @Test func rapidSessionsKeepTheTrueOriginalVolume() async {
            let ducker = makeDucker()
            ducker.begin()
            ducker.end()
            ducker.begin()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.05) < 0.001)
            #expect(speakers.unprotectedWrites == 0)
        }

        // MARK: Failures

        @Test func aFailedFadeKeepsTheOriginalVolumeAndClearsRecovery() async {
            speakers.failsNextWrite = true
            let ducker = makeDucker()
            ducker.begin()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.5) < 0.001)
            #expect(!hasSnapshot)
        }

        @Test func aFailedRecoveryKeepsItsSnapshotForARetry() async throws {
            speakers.volume = 0.05
            speakers.failsNextWrite = true
            try save(duckedSnapshot)
            let ducker = makeDucker()
            ducker.recover()
            await ducker.waitForTransition()
            #expect(speakers.volume == 0.05)
            #expect(hasSnapshot)

            ducker.recover()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.5) < 0.001)
            #expect(speakers.unprotectedWrites == 0)
        }

        @Test func recoveryWaitsForTheOriginalDeviceAfterTheOutputChanges() async throws {
            let headphones = Device(uid: "headphones", volume: 0.7)
            let speakers = speakers
            let fileURL = fileURL
            let ducker = DictationAudioDucker(
                fileURL: fileURL,
                defaultOutput: { headphones.output(recordedAt: fileURL) },
                resolveOutput: { uid in
                    uid == speakers.uid && speakers.isConnected ? speakers.output(recordedAt: fileURL) : nil
                })
            speakers.isConnected = false
            speakers.volume = 0.05
            try save(duckedSnapshot)
            ducker.recover()
            ducker.begin()
            await ducker.waitForTransition()
            #expect(headphones.writes.isEmpty, "a different output is never ducked")
            #expect(hasSnapshot, "an unavailable device keeps its snapshot")

            speakers.isConnected = true
            ducker.recover()
            await ducker.waitForTransition()
            #expect(abs(speakers.volume - 0.5) < 0.001)
            #expect(headphones.volume == 0.7)
            #expect(speakers.unprotectedWrites == 0)
        }

        @Test func invalidRecoveryDataIsDiscardedWithoutTouchingTheVolume() async throws {
            try save(DictationVolumeSnapshot(deviceUID: "speakers", original: 2, lastSet: 0.5))
            let ducker = makeDucker()
            ducker.recover()
            await ducker.waitForTransition()
            #expect(speakers.writes.isEmpty)
            #expect(!hasSnapshot)
        }

        @Test func unavailableRecoveryStoragePreventsUnprotectedDucking() async throws {
            let blocker = scratch.url.appending(path: "not-a-directory")
            try Data().write(to: blocker)
            let ducker = makeDucker(at: blocker.appending(path: "volume.json"))
            ducker.begin()
            await ducker.waitForTransition()
            #expect(speakers.writes.isEmpty)
        }
    }
}
