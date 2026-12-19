import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Runtime {
    @MainActor
    @Suite("Processes")
    struct ExtensionProcessControllerTests {
        @Test func staleRowWithReusedPIDNeverReachesConfirmation() async throws {
            let old = target(pid: 80_101, generation: 1)
            let replacement = target(pid: old.instance.pid, generation: 2)
            let controller = ExtensionProcessController(
                capture: { _ in .found(replacement) },
                signal: { _, _ in
                    Issue.record("A replacement must never receive the signal")
                    return .denied
                },
                confirm: { _, _, _ in
                    Issue.record("A stale row must never offer confirmation")
                    return true
                })
            let result = try await controller.perform(.terminate, on: [old.instance])
            #expect(result == [.init(instance: old.instance, outcome: .stale)])
        }

        @Test func groupApprovalBindsTheOriginalInstancesAndReturnsPartialResults() async throws {
            let first = target(pid: 80_102, generation: 1)
            let second = target(pid: 80_103, generation: 1)
            let replacement = target(pid: first.instance.pid, generation: 2)
            var current = [first.instance.pid: first, second.instance.pid: second]
            var signalled: [ExtensionWire.ProcessInstance] = []
            let controller = ExtensionProcessController(
                capture: { current[$0].map(ExtensionProcessSystem.Lookup.found) ?? .unavailable(.stale) },
                signal: { target, force in
                    #expect(force)
                    signalled.append(target.instance)
                    return .requested
                },
                confirm: { _, message, _ in
                    #expect(message.split(separator: "\n").count == 2)
                    #expect(message.contains(String(first.instance.pid)))
                    #expect(message.contains(String(second.instance.pid)))
                    current[first.instance.pid] = replacement
                    return true
                })
            let result = try await controller.perform(.forceTerminate, on: [first.instance, second.instance])
            #expect(
                result == [
                    .init(instance: first.instance, outcome: .stale),
                    .init(instance: second.instance, outcome: .requested)
                ])
            #expect(signalled == [second.instance])
        }

        @Test func exitBetweenRevalidationAndTheKernelCallIsReportedAsStale() async throws {
            let process = target(pid: 80_104, generation: 1)
            var attempts = 0
            let controller = ExtensionProcessController(
                capture: { _ in .found(process) },
                signal: { target, force in
                    #expect(!force)
                    #expect(target.instance == process.instance)
                    attempts += 1
                    return .stale
                },
                confirm: { _, _, _ in true })
            let result = try await controller.perform(.terminate, on: [process.instance])
            #expect(result == [.init(instance: process.instance, outcome: .stale)])
            #expect(attempts == 1)
        }

        @Test func canceledConfirmationAndCanceledTaskHaveNoEffects() async throws {
            let process = target(pid: 80_105, generation: 1)
            var controller = ExtensionProcessController(
                capture: { _ in .found(process) },
                signal: { _, _ in
                    Issue.record("Canceled action sent a signal")
                    return .denied
                },
                confirm: { _, _, _ in false })
            #expect(try await controller.perform(.terminate, on: [process.instance]) == nil)

            let (entered, enteredContinuation) = AsyncStream<Void>.makeStream()
            let (released, releasedContinuation) = AsyncStream<Void>.makeStream()
            controller.confirm = { _, _, _ in
                enteredContinuation.yield()
                var iterator = released.makeAsyncIterator()
                _ = await iterator.next()
                return true
            }
            let action = Task { try await controller.perform(.forceTerminate, on: [process.instance]) }
            var iterator = entered.makeAsyncIterator()
            _ = await iterator.next()
            action.cancel()
            releasedContinuation.finish()
            enteredContinuation.finish()
            await #expect(throws: CancellationError.self) { try await action.value }
        }

        @Test func cancellationDuringProcessRevalidationPreventsTheSignal() async throws {
            let process = target(pid: 80_111, generation: 1)
            let (revalidating, started) = AsyncStream<Void>.makeStream()
            defer { started.finish() }
            var approved = false
            var resumeLookup: CheckedContinuation<ExtensionProcessSystem.Lookup, Never>?
            let controller = ExtensionProcessController(
                capture: { _ in
                    guard approved else { return .found(process) }
                    return await withCheckedContinuation { continuation in
                        resumeLookup = continuation
                        started.yield()
                    }
                },
                signal: { _, _ in
                    Issue.record("Canceled action sent a signal")
                    return .denied
                },
                confirm: { _, _, _ in
                    approved = true
                    return true
                })
            let action = Task { try await controller.perform(.terminate, on: [process.instance]) }
            var iterator = revalidating.makeAsyncIterator()
            _ = await iterator.next()
            action.cancel()
            try #require(resumeLookup).resume(returning: .found(process))
            await #expect(throws: CancellationError.self) { try await action.value }
        }

        @Test func targetMustHaveTheSameRealEffectiveAndSavedUserID() {
            let user: uid_t = 501
            var process = proc_bsdinfo()
            process.pbi_ruid = user
            process.pbi_uid = user
            process.pbi_svuid = user
            #expect(ExtensionProcessSystem.allowsControl(process, user: user))

            process.pbi_svuid = 0
            #expect(!ExtensionProcessSystem.allowsControl(process, user: user))
        }

        @Test func protectedProcessesAreSkippedAndPermissionDenialHasAnOutcome() async throws {
            let worker = target(pid: 80_106, generation: 1)
            let otherUser = target(pid: 80_107, generation: 1)
            let eligible = target(pid: 80_108, generation: 1)
            var seen: [pid_t] = []
            let controller = ExtensionProcessController(
                protectedProcessIDs: { [worker.instance.pid] },
                capture: { pid in
                    seen.append(pid)
                    return pid == otherUser.instance.pid ? .unavailable(.protected) : .found(eligible)
                },
                signal: { target, _ in
                    #expect(target.instance == eligible.instance)
                    return .denied
                },
                confirm: { _, message, _ in
                    #expect(message.contains(String(eligible.instance.pid)))
                    #expect(!message.contains(String(otherUser.instance.pid)))
                    return true
                })
            let result = try await controller.perform(
                .terminate, on: [worker.instance, otherUser.instance, eligible.instance])
            #expect(
                result?.map(\.outcome) == [.protected, .protected, .denied])
            #expect(!seen.contains(worker.instance.pid))
        }

        @Test func duplicateTargetsAndGroupRestartAreInvalid() async {
            let first = target(pid: 80_109, generation: 1).instance
            let second = target(pid: 80_110, generation: 1).instance
            let controller = ExtensionProcessController(capture: { _ in
                Issue.record("Invalid groups reached process lookup")
                return .unavailable(.unsupported)
            })
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await controller.perform(.terminate, on: [first, first])
            }
            await #expect(throws: ExtensionWire.HostCallError.self) {
                try await controller.perform(.restart, on: [first, second])
            }
        }

        private func target(pid: Int32, generation: UInt8) -> ExtensionProcessSystem.Target {
            .init(
                instance: .init(
                    pid: pid, startedAtMicroseconds: 1_788_000_000_000_000,
                    auditIdentity: Data(repeating: generation, count: 32)),
                executable: URL(filePath: "/Applications/Fixture.app/Contents/MacOS/fixture"),
                auditToken: audit_token_t())
        }
    }
}
