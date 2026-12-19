import Foundation
import Testing

@testable import Tinycast

extension UpdatesSuite {
    @MainActor
    @Suite("Checks", .timeLimit(.minutes(1)))
    struct UpdateCheckTests {
        @Test func stoppingDuringStartupDoesNotFetchAnnounceOrCreateACache() async throws {
            let scenario = try Scenario()
            let store = scenario.store()
            var offers: [AvailableRelease] = []
            store.onUpdateAvailable = { offers.append($0) }
            defer { store.stop() }
            var waits = scenario.waits.stream.makeAsyncIterator()

            store.start(after: .milliseconds(10))
            let pump = try #require(store.pump)
            defer { pump.cancel() }
            let startup = try #require(await waits.next())
            #expect(startup.delay == .milliseconds(10))
            #expect(startup.tolerance == nil)

            store.stop()
            try #require(pump.isCancelled)
            startup.wake.yield(())
            await pump.value

            #expect(scenario.fetches.count == 0)
            #expect(offers.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: scenario.file.path))
        }

        @Test func restartingAfterCancellationChecksOnceAndManualChecksStayIndependent() async throws {
            let scenario = try Scenario()
            try scenario.seedStaleRelease()
            let original = try Data(contentsOf: scenario.file)
            let store = scenario.store()
            var offers: [AvailableRelease] = []
            store.onUpdateAvailable = { offers.append($0) }
            defer {
                store.stop()
                scenario.fetches.finish()
            }
            var waits = scenario.waits.stream.makeAsyncIterator()
            var requests = scenario.fetches.requests.stream.makeAsyncIterator()

            store.start(after: .zero)
            let cancelledPump = try #require(store.pump)
            defer { cancelledPump.cancel() }
            let firstStartup = try #require(await waits.next())
            firstStartup.wake.yield(())
            let first = try #require(await requests.next())
            #expect(first == 1)
            #expect(store.isChecking)
            store.stop()
            try #require(cancelledPump.isCancelled)
            scenario.fetches.reply(to: first, with: Self.feed("1.2.0"))
            await cancelledPump.value

            #expect(!store.isChecking)
            #expect(scenario.fetches.cancelled == [first])
            #expect(store.latest?.version == AppVersion("1.1.0"))
            #expect(offers.isEmpty)
            #expect(try Data(contentsOf: scenario.file) == original)

            store.start(after: .zero)
            let secondStartup = try #require(await waits.next())
            secondStartup.wake.yield(())
            let second = try #require(await requests.next())
            #expect(second == 2)
            scenario.fetches.reply(to: second, with: Self.feed("1.2.0"))
            let refresh = try #require(await waits.next())

            #expect(refresh.delay == .seconds(12 * 3600))
            #expect(refresh.tolerance == .seconds(15))
            #expect(scenario.fetches.cancelled == [first])
            #expect(store.update?.version == AppVersion("1.2.0"))
            #expect(offers.map(\.version) == [AppVersion("1.2.0")])

            store.start(after: .zero)
            let thirdStartup = try #require(await waits.next())
            thirdStartup.wake.yield(())
            let cachedRefresh = try #require(await waits.next())

            #expect(cachedRefresh.delay > .zero)
            #expect(cachedRefresh.delay <= refresh.delay)
            #expect(scenario.fetches.count == 2)
            #expect(offers.count == 1)

            store.stop()
            let manual = Task { await store.check() }
            defer { manual.cancel() }
            let third = try #require(await requests.next())
            #expect(third == 3)
            store.stop()
            scenario.fetches.reply(to: third, with: Self.feed("1.3.0"))
            let answered = await manual.value

            #expect(answered)
            #expect(scenario.fetches.cancelled == [first])
            #expect(store.update?.version == AppVersion("1.3.0"))
            #expect(offers.count == 1)
            #expect(scenario.store().latest == store.latest)
        }

        @Test func aManualCheckGetsItsOwnResponseWhileTheAutomaticCheckIsInFlight() async throws {
            let scenario = try Scenario()
            let store = scenario.store()
            defer {
                store.stop()
                scenario.fetches.finish()
            }
            var waits = scenario.waits.stream.makeAsyncIterator()
            var requests = scenario.fetches.requests.stream.makeAsyncIterator()

            store.start(after: .zero)
            let startup = try #require(await waits.next())
            startup.wake.yield(())
            let automatic = try #require(await requests.next())

            let manual = Task { await store.check() }
            defer { manual.cancel() }
            let requested = try #require(await requests.next())
            #expect(automatic == 1)
            #expect(requested == 2)
            scenario.fetches.reply(to: automatic, with: Self.feed("1.1.0"))
            scenario.fetches.reply(to: requested, with: Self.feed("1.1.0"))
            let answered = await manual.value
            _ = try #require(await waits.next())

            #expect(answered)
            #expect(!store.isChecking)
            #expect(store.update?.version == AppVersion("1.1.0"))
        }

        @Test(arguments: [
            ("1.1.0", InstallOutcome.installed),
            ("1.0.0", .notInstalled),
            ("1.2.0", .superseded)
        ])
        private func theFirstLaunchConsumesTheInstallRecord(
            _ running: String, _ outcome: InstallOutcome
        ) throws {
            let scenario = try Scenario()
            try scenario.seedStaleRelease()
            let installed = try #require(AppVersion("1.1.0"))
            scenario.store().recordInstall(of: installed)

            let runningVersion = try #require(AppVersion(running))
            let relaunched = scenario.store(running: runningVersion)
            #expect(relaunched.latest?.version == installed)
            #expect(relaunched.takeInstallReport() == outcome.report(for: installed))
            #expect(relaunched.takeInstallReport() == nil)
            #expect(scenario.store(running: installed).takeInstallReport() == nil)
        }

        @Test func aPostponedRecordSkipsChecksAndForgetsTheInstallUntilItsDate() async throws {
            let scenario = try Scenario()
            scenario.store().recordInstall(of: try #require(AppVersion("1.1.0")))
            let resume = Date.now.addingTimeInterval(3 * 86_400)
            try UpdateCheckStore.postponeChecks(until: resume, in: scenario.file)
            let store = scenario.store()
            defer { store.stop() }
            var waits = scenario.waits.stream.makeAsyncIterator()

            #expect(store.lastCheckedAt == resume)
            #expect(store.takeInstallReport() == nil)
            store.start(after: .zero)
            let pump = try #require(store.pump)
            defer { pump.cancel() }
            try #require(await waits.next()).wake.yield(())
            let next = try #require(await waits.next())

            #expect(next.delay == .seconds(12 * 3600))
            #expect(scenario.fetches.count == 0)
            #expect(store.update == nil)
        }

        private enum InstallOutcome: Sendable {
            case installed, notInstalled, superseded

            func report(for version: AppVersion) -> UpdateCheckStore.InstallReport? {
                switch self {
                case .installed: .installed(version)
                case .notInstalled: .notInstalled(version)
                case .superseded: nil
                }
            }
        }

        private static func feed(_ version: String) -> Data {
            Data(
                """
                [{"tag_name":"v\(version)","prerelease":false,"draft":false,"assets":[
                    {"name":"Tinycast-\(version).zip","size":100,
                     "browser_download_url":"https://example.com/update.zip"}
                ]}]
                """.utf8)
        }

        private struct Wait {
            let delay: Duration
            let tolerance: Duration?
            let wake: AsyncStream<Void>.Continuation
        }

        @MainActor
        private final class Scenario {
            private let scratch: ScratchDirectory
            let file: URL
            let fetches = Fetches()
            let waits = AsyncStream<Wait>.makeStream()

            init() throws {
                scratch = try ScratchDirectory("update-check")
                file = scratch.url.appending(path: "update-check.json")
            }

            func store(running: AppVersion? = AppVersion("1.0.0")) -> UpdateCheckStore {
                UpdateCheckStore(
                    channel: .stable, runningVersion: running, fileURL: file,
                    fetch: { [fetches] in await fetches.fetch() },
                    wait: { [waits] delay, tolerance in
                        try Task.checkCancellation()
                        let gate = AsyncStream<Void>.makeStream()
                        waits.continuation.yield(
                            Wait(delay: delay, tolerance: tolerance, wake: gate.continuation))
                        var events = gate.stream.makeAsyncIterator()
                        _ = await events.next()
                        try Task.checkCancellation()
                    })
            }

            func seedStaleRelease() throws {
                let release = try #require(
                    ReleaseFeed.newest(from: UpdateCheckTests.feed("1.1.0"), channel: .stable))
                let cache: [String: Any] = [
                    "lastCheckedAt": Date.distantPast.timeIntervalSinceReferenceDate,
                    "latest": try JSONSerialization.jsonObject(with: JSONEncoder().encode(release))
                ]
                try JSONSerialization.data(withJSONObject: cache).write(to: file)
            }
        }

        @MainActor
        private final class Fetches {
            let requests = AsyncStream<Int>.makeStream()
            private(set) var count = 0
            private(set) var cancelled: Set<Int> = []
            private var pending: [Int: CheckedContinuation<Data?, Never>] = [:]
            private var finished = false

            func fetch() async -> Data? {
                guard !finished else { return nil }
                count += 1
                let id = count
                let data = await withCheckedContinuation { response in
                    pending[id] = response
                    requests.continuation.yield(id)
                }
                if Task.isCancelled { cancelled.insert(id) }
                return data
            }

            func reply(to id: Int, with data: Data) {
                pending.removeValue(forKey: id)?.resume(returning: data)
            }

            func finish() {
                finished = true
                requests.continuation.finish()
                for response in pending.values { response.resume(returning: nil) }
                pending.removeAll()
            }
        }
    }
}
