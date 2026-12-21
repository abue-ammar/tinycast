import Foundation

/// One repeating timer per command that refreshes in the background, while it stays wanted.
@MainActor
final class ExtensionRefreshScheduler {
    typealias Wait = @MainActor (_ duration: Duration, _ tolerance: Duration) async throws -> Void

    private struct Schedule {
        let interval: ExtensionManifest.Interval
        let timer: Task<Void, Never>
    }

    private var schedules: [ExtensionCommandID: Schedule] = [:]
    private let snapshots: ExtensionSnapshotStore
    private let now: () -> Date
    private let wait: Wait
    private let fire: (ExtensionCommandID) -> Void

    init(
        snapshots: ExtensionSnapshotStore, now: @escaping () -> Date = Date.init,
        wait: @escaping Wait = { try await Task.sleep(for: $0, tolerance: $1, clock: .continuous) },
        fire: @escaping (ExtensionCommandID) -> Void
    ) {
        self.snapshots = snapshots
        self.now = now
        self.wait = wait
        self.fire = fire
    }

    isolated deinit {
        for schedule in schedules.values { schedule.timer.cancel() }
    }

    /// An unchanged schedule keeps its timer, so the refresh it is waiting for still comes on time.
    func schedule(_ wanted: [ExtensionCommandID: ExtensionManifest.Interval]) {
        for (id, schedule) in schedules where wanted[id] != schedule.interval {
            schedule.timer.cancel()
            schedules[id] = nil
        }
        for (id, interval) in wanted where schedules[id] == nil {
            schedules[id] = Schedule(interval: interval, timer: repeating(id, every: interval))
        }
    }

    static func remaining(
        _ interval: ExtensionManifest.Interval, since last: Date, now: Date
    ) -> Duration {
        let elapsed = max(0, now.timeIntervalSince(last))
        guard elapsed < Double(interval.seconds) else { return .zero }
        return .seconds(interval.seconds) - .seconds(elapsed)
    }

    /// The first wait counts from the last refresh, so a relaunch doesn't restart a long interval.
    private func repeating(
        _ id: ExtensionCommandID, every interval: ExtensionManifest.Interval
    ) -> Task<Void, Never> {
        let period = Duration.seconds(interval.seconds)
        let first =
            snapshots.lastRefresh(of: id).map {
                Self.remaining(interval, since: $0, now: now())
            } ?? period
        return Task { [weak self, wait] in
            var delay = first
            while !Task.isCancelled {
                do {
                    // Apple advises a tenth of the interval as tolerance, so macOS can batch wakes.
                    try await wait(delay, period / 10)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                fired(id)
                delay = period
            }
        }
    }

    private func fired(_ id: ExtensionCommandID) {
        snapshots.setLastRefresh(now(), of: id)
        fire(id)
    }
}
