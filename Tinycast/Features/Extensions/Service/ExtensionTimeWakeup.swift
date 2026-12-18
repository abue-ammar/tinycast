import AppKit

@MainActor
final class ExtensionTimeWakeup {
    private let now: () -> Date
    private let fire: () -> Void
    private var timer: Timer?
    private var wake: NotificationCenter.ObservationToken?
    private var clockChange: NotificationCenter.ObservationToken?
    private var zoneChange: NotificationCenter.ObservationToken?

    init(now: @escaping () -> Date, fire: @escaping () -> Void) {
        self.now = now
        self.fire = fire
    }

    isolated deinit { stop() }

    func arm(at date: Date?, observesChanges: Bool) {
        timer?.invalidate()
        timer = nil
        guard observesChanges else { return stop() }
        if let date {
            let delay = max(0, date.timeIntervalSince(now()))
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] fired in
                let identifier = ObjectIdentifier(fired)
                MainActor.assumeIsolated {
                    guard let self, let timer = self.timer, ObjectIdentifier(timer) == identifier else {
                        return
                    }
                    self.fire()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        guard wake == nil else { return }
        let workspace = NSWorkspace.shared
        wake = workspace.notificationCenter.addObserver(of: workspace, for: .didWake) { [weak self] _ in
            self?.fire()
        }
        clockChange = NotificationCenter.default.addObserver(
            of: Date.self, for: .systemClockDidChange
        ) { [weak self] _ in self?.fire() }
        zoneChange = NotificationCenter.default.addObserver(
            of: TimeZone.self, for: .systemTimeZoneDidChange
        ) { [weak self] _ in self?.fire() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        if let clockChange { NotificationCenter.default.removeObserver(clockChange) }
        if let zoneChange { NotificationCenter.default.removeObserver(zoneChange) }
        wake = nil
        clockChange = nil
        zoneChange = nil
    }
}
