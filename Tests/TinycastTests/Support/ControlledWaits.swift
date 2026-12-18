import Foundation
import Testing

@MainActor
final class ControlledWaits {
    struct Wait: Sendable {
        let duration: Duration
        fileprivate let continuation: AsyncStream<Void>.Continuation

        func release() { continuation.finish() }
    }

    private let requests = AsyncStream<Wait>.makeStream()
    private var pending: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var passesThrough = false

    func next(sourceLocation: SourceLocation = #_sourceLocation) async throws -> Wait {
        var iterator = requests.stream.makeAsyncIterator()
        return try #require(await iterator.next(), sourceLocation: sourceLocation)
    }

    func suspend(for duration: Duration) async throws {
        try Task.checkCancellation()
        guard !passesThrough else { return }
        let id = UUID()
        let gate = AsyncStream<Void>.makeStream()
        pending[id] = gate.continuation
        defer { pending.removeValue(forKey: id) }
        requests.continuation.yield(Wait(duration: duration, continuation: gate.continuation))
        var iterator = gate.stream.makeAsyncIterator()
        _ = await iterator.next()
        try Task.checkCancellation()
    }

    func releaseAll() {
        passesThrough = true
        for gate in pending.values { gate.finish() }
    }

    isolated deinit { requests.continuation.finish() }
}
