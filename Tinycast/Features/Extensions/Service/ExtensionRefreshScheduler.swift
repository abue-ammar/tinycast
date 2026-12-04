import Foundation

/// One repeating timer per command that refreshes in the background, for as long as it stays wanted.
@MainActor
final class ExtensionRefreshScheduler {
    typealias Wait = @MainActor (_ duration: Duration, _ tolerance: Duration) async throws -> Void

    private struct Schedule {
        let interval: ExtensionManifest.Interval
        let timer: Task<Void, Never>
    }

    private var schedules: [ExtensionCommandID: Schedule] = [:]
    private let wait: Wait
    private let fire: (ExtensionCommandID) -> Void

    init(
        wait: @escaping Wait = { try await Task.sleep(for: $0, tolerance: $1) },
        fire: @escaping (ExtensionCommandID) -> Void
    ) {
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

    /// A tenth of the interval as tolerance, as Apple advises, lets macOS coalesce the wake.
    private func repeating(
        _ id: ExtensionCommandID, every interval: ExtensionManifest.Interval
    ) -> Task<Void, Never> {
        let period = Duration.seconds(interval.minutes * 60)
        return Task { [weak self, wait] in
            while !Task.isCancelled {
                do {
                    try await wait(period, period / 10)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                self?.fire(id)
            }
        }
    }
}
