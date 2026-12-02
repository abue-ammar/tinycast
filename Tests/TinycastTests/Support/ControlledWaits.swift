import Foundation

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

    var waits: AsyncStream<Wait> { requests.stream }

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
