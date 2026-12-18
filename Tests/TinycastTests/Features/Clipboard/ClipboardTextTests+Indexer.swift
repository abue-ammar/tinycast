import Foundation
import Synchronization
import Testing

@testable import Tinycast

extension ClipboardSuite.ClipboardTextTests {
    @Test(.timeLimit(.minutes(1)))
    func aBusyMacDefersExtractionUntilIdle() async throws {
        let scenario = try IndexerScenario(in: scratch, holdingWaits: true, idle: false) { _ in "recognized" }
        let item = try scenario.capture("/tmp/fixture.pdf")
        scenario.indexer.start()
        defer { scenario.indexer.stop() }

        try await scenario.waits.next().resume()
        let idleWindow = try await scenario.waits.next()
        #expect(idleWindow.duration == .seconds(2))
        #expect(scenario.extractor.count == 0)

        scenario.idle.value = true
        idleWindow.resume()
        try await scenario.waits.next().resume()
        #expect(try await scenario.extractor.nextStart() == item.id)

        scenario.indexer.stop()
        await scenario.indexer.waitUntilStopped()
    }

    @Test(.timeLimit(.minutes(1)))
    func stoppingCancelsTheInFlightResultAndStartingResumesIt() async throws {
        let scenario = try IndexerScenario(in: scratch) { call in
            if call == 1 { try await ScriptedExtractor.holdUntilCancelled() }
            return "scheduled result"
        }
        let item = try scenario.capture("/tmp/fixture.pdf")
        scenario.indexer.start()
        #expect(try await scenario.extractor.nextStart() == item.id)

        scenario.indexer.stop()
        await scenario.indexer.waitUntilStopped()
        #expect(scenario.store.nextExtractionItem()?.id == item.id)

        scenario.indexer.start()
        await scenario.indexer.waitUntilStopped()
        #expect(scenario.extractor.count == 2)
        #expect(scenario.store.nextExtractionItem() == nil)

        _ = try scenario.capture("/tmp/second.pdf")
        await scenario.indexer.waitUntilStopped()
        #expect(scenario.extractor.count == 3)
        scenario.indexer.stop()
    }

    /// `applyClipboardTextSearch` never waits between the two, so a cancelled run must requeue.
    @Test(.timeLimit(.minutes(1)))
    func stopFollowedImmediatelyByStartDrainsTheQueue() async throws {
        let scenario = try IndexerScenario(in: scratch) { _ in "scheduled result" }
        scenario.indexer.start()
        await scenario.indexer.waitUntilStopped()

        let item = try scenario.capture("/tmp/third.pdf")
        scenario.indexer.stop()
        scenario.indexer.start()
        #expect(try await scenario.extractor.nextStart() == item.id)
        await scenario.indexer.waitUntilStopped()
        #expect(scenario.store.nextExtractionItem() == nil)
        scenario.indexer.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func clearingDiscardsAnInFlightResult() async throws {
        let release = AsyncStream<Void>.makeStream()
        let scenario = try IndexerScenario(in: scratch) { _ in
            var events = release.stream.makeAsyncIterator()
            _ = await events.next()
            return "scheduled result"
        }
        _ = try scenario.capture("/tmp/fixture.pdf")
        scenario.indexer.start()
        _ = try await scenario.extractor.nextStart()

        scenario.store.clearAll()
        release.continuation.finish()
        await scenario.indexer.waitUntilStopped()
        #expect(await Self.settledSearch("scheduled", filter: .all, in: scenario.store).isEmpty)
        scenario.indexer.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func persistentFailuresStopAfterThreeAttempts() async throws {
        let scenario = try IndexerScenario(in: scratch) { _ in throw ExtractionFailure() }
        _ = try scenario.capture("/tmp/failure.pdf")
        scenario.indexer.start()
        await scenario.indexer.waitUntilStopped()

        #expect(scenario.extractor.count == 3)
        #expect(scenario.store.nextExtractionRetry == nil)
        #expect(scenario.store.nextExtractionItem() == nil)
        scenario.indexer.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func reenablingRetriesAnExhaustedItemAndSuccessClearsItsRetryState() async throws {
        let scenario = try IndexerScenario(in: scratch) { call in
            guard call > 3 else { throw ExtractionFailure() }
            return "RECOVERED 4826"
        }
        let store = scenario.store
        let failed = try scenario.capture("/tmp/failure.pdf")
        scenario.indexer.start()
        await scenario.indexer.waitUntilStopped()
        scenario.indexer.stop()
        try #require(scenario.extractor.count == 3)

        try #require(store.setTextSearchEnabled(false))
        try #require(store.setTextSearchEnabled(true))
        #expect(store.nextExtractionItem()?.id == failed.id)

        scenario.indexer.start()
        await scenario.indexer.waitUntilStopped()
        #expect(scenario.extractor.count == 4)
        #expect(store.nextExtractionItem() == nil)
        #expect(await Self.settledSearch("RECOVERED", filter: .file, in: store).count == 1)
        #expect(store.nextExtractionRetry == nil)
        scenario.indexer.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func aFreshCaptureWakesTheRetryWait() async throws {
        let scenario = try IndexerScenario(in: scratch, holdingWaits: true) { _ in "fresh" }
        let store = scenario.store
        let later = try scenario.capture("/tmp/later.pdf")
        store.recordExtractionFailure(
            for: later, generation: store.extractionGeneration, retryAt: .distantFuture)
        scenario.indexer.start()
        defer { scenario.indexer.stop() }

        try await scenario.waits.next().resume()
        let retry = try await scenario.waits.next()
        #expect(retry.duration >= .seconds(Date.distantFuture.timeIntervalSinceNow))

        let fresh = try scenario.capture("/tmp/fresh.pdf")
        try await scenario.waits.next().resume()
        #expect(try await scenario.extractor.nextStart() == fresh.id)

        scenario.indexer.stop()
        await scenario.indexer.waitUntilStopped()
    }

    @Test func backoffDelaysARetryUntilItIsDue() throws {
        let scenario = try IndexerScenario(in: scratch) { _ in "" }
        let item = try scenario.capture("/tmp/later.pdf")
        let now = Date()
        scenario.store.recordExtractionFailure(
            for: item, generation: scenario.store.extractionGeneration, retryAt: now.addingTimeInterval(30))
        #expect(scenario.store.nextExtractionItem(now: now) == nil)
        #expect(scenario.store.nextExtractionItem(now: now.addingTimeInterval(31))?.id == item.id)
    }

    @Test func deletingAnItemRemovesItsRetryState() throws {
        let scenario = try IndexerScenario(in: scratch) { _ in "" }
        let store = scenario.store
        let item = try scenario.capture("/tmp/later.pdf")
        let generation = store.extractionGeneration
        let now = Date()
        store.recordExtractionFailure(for: item, generation: generation, retryAt: now.addingTimeInterval(30))
        try #require(store.nextExtractionRetry != nil)

        store.remove(item)
        #expect(store.nextExtractionRetry == nil)
        store.recordExtractionFailure(for: item, generation: generation, retryAt: now)
        #expect(store.nextExtractionRetry == nil)
    }

    @Test func anEmptyRecognitionIsRetriedOnlyAfterReenabling() throws {
        let scenario = try IndexerScenario(in: scratch) { _ in "" }
        let store = scenario.store
        let empty = try scenario.capture("/tmp/empty.pdf")
        try #require(store.setExtractedText("", for: empty, generation: store.extractionGeneration))
        #expect(store.nextExtractionItem() == nil)

        try #require(store.setTextSearchEnabled(false))
        try #require(store.setTextSearchEnabled(true))
        #expect(store.nextExtractionItem()?.id == empty.id)
    }
}

private struct ExtractionFailure: Error {}

/// Text search on, wired as `AppCore` wires it; a failed item is due again at once.
@MainActor
private final class IndexerScenario {
    let store: ClipboardStore
    let extractor: ScriptedExtractor
    let waits: Waits
    let idle: Flag
    let indexer: ClipboardTextIndexer

    init(
        in scratch: ScratchDirectory, holdingWaits: Bool = false,
        idle: Bool = true, answer: @escaping @Sendable (Int) async throws -> String
    ) throws {
        try #require(holdingWaits || idle, "a busy check behind waits that return at once spins main")
        let store = ClipboardStore(directory: scratch.url.appending(path: "indexer"))
        try #require(store.setTextSearchEnabled(true))
        let extractor = ScriptedExtractor(answer: answer)
        let waits = Waits(holding: holdingWaits)
        let flag = Flag(idle)
        let indexer = ClipboardTextIndexer(
            store: store, retryDelay: 0, canRun: { flag.value },
            extract: { try await extractor.extract($0) }, wait: { try await waits.wait($0) })
        store.onItemsChanged = { [weak indexer] in indexer?.schedule() }
        self.store = store
        self.extractor = extractor
        self.waits = waits
        self.idle = flag
        self.indexer = indexer
    }

    isolated deinit {
        indexer.stop()
        store.close()
    }

    func capture(_ path: String) throws -> ClipboardItem {
        store.addFiles([path], sourceBundleID: nil)
        return try #require(store.items.first)
    }
}

@MainActor
private final class Flag {
    var value: Bool

    init(_ value: Bool) {
        self.value = value
    }
}

@MainActor
private final class Waits {
    struct Wait {
        let duration: Duration
        private let gate: AsyncStream<Void>.Continuation

        init(duration: Duration, gate: AsyncStream<Void>.Continuation) {
            self.duration = duration
            self.gate = gate
        }

        func resume() {
            gate.finish()
        }
    }

    private let holding: Bool
    private let requests = AsyncStream<Wait>.makeStream()

    init(holding: Bool) {
        self.holding = holding
    }

    func wait(_ duration: Duration) async throws {
        try Task.checkCancellation()
        guard holding else { return }
        let gate = AsyncStream<Void>.makeStream()
        requests.continuation.yield(Wait(duration: duration, gate: gate.continuation))
        var events = gate.stream.makeAsyncIterator()
        _ = await events.next()
        try Task.checkCancellation()
    }

    func next() async throws -> Wait {
        var waits = requests.stream.makeAsyncIterator()
        return try #require(await waits.next())
    }
}

private final class ScriptedExtractor: Sendable {
    private let calls = Mutex(0)
    private let started = AsyncStream<UUID>.makeStream()
    private let answer: @Sendable (Int) async throws -> String

    init(answer: @escaping @Sendable (Int) async throws -> String) {
        self.answer = answer
    }

    var count: Int { calls.withLock { $0 } }

    func extract(_ item: ClipboardItem) async throws -> String {
        let call = calls.withLock {
            $0 += 1
            return $0
        }
        started.continuation.yield(item.id)
        return try await answer(call)
    }

    func nextStart() async throws -> UUID {
        var starts = started.stream.makeAsyncIterator()
        return try #require(await starts.next())
    }

    /// Suspends until cancelled, as the helper's process is when the indexer stops.
    static func holdUntilCancelled() async throws {
        let (held, keeper) = AsyncStream.makeStream(of: Void.self)
        for await _ in held {}
        keeper.finish()
        throw CancellationError()
    }
}
