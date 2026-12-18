import Foundation
import Observation

@MainActor @Observable
final class FlightTracker {
    struct Snapshot {
        let number: FlightNumber
        let result: FlightService.Result
        let now: Date

        func updateInterval(showingDetails: Bool) -> Duration? {
            guard showingDetails else { return .seconds(30) }
            return result.route?.phase == .inFlight ? .seconds(60) : nil
        }
    }

    private struct Entry {
        let number: FlightNumber
        let result: FlightService.Result
        let expires: Date
    }

    private static let capacity = 128
    private static let flightLifetime: TimeInterval = 300
    @ObservationIgnored private var cache: [Entry] = []
    @ObservationIgnored private var retryAfter: Date?
    @ObservationIgnored private var generation = 0
    private(set) var snapshot: Snapshot?
    private(set) var loading = false
    private(set) var revision = 0

    func refresh(_ number: FlightNumber) {
        guard !loading else { return }
        cache.removeAll { $0.number == number }
        revision += 1
    }

    func update(
        _ number: FlightNumber, isCurrent: () -> Bool,
        now: () -> Date = Date.init,
        lookup: (FlightNumber) async throws -> FlightService.Result = FlightService.lookup
    ) async {
        guard !Task.isCancelled, isCurrent() else { return }
        generation += 1
        let request = generation
        defer { if request == generation { loading = false } }
        let start = now()
        if let entry = cache.first(where: { $0.number == number && $0.expires > start }) {
            snapshot = Snapshot(number: number, result: entry.result, now: start)
            return
        }
        if let retryAfter, retryAfter > start {
            snapshot = Snapshot(
                number: number, result: .rateLimited(retryAfter.timeIntervalSince(start)), now: start)
            return
        }
        if let previous = snapshot,
            previous.number != number || start.timeIntervalSince(previous.now) >= Self.flightLifetime
        {
            snapshot = nil
        }
        loading = true
        let result: FlightService.Result
        do {
            result = try await lookup(number)
        } catch is CancellationError {
            return
        } catch {
            result = .unavailable
        }
        guard !Task.isCancelled, request == generation, isCurrent() else { return }
        let received = now()
        snapshot = Snapshot(number: number, result: result, now: received)
        let lifetime: TimeInterval
        switch result {
        case .found: lifetime = Self.flightLifetime
        case .notFound: lifetime = 86400
        case .rateLimited(let seconds):
            retryAfter = received.addingTimeInterval(seconds)
            return
        case .unavailable: return
        }
        cache.removeAll { $0.expires <= received || $0.number == number }
        if cache.count == Self.capacity { cache.removeFirst() }
        cache.append(Entry(number: number, result: result, expires: received.addingTimeInterval(lifetime)))
    }
}
