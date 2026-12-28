import AppKit

@MainActor
final class ExtensionTimeWakeup {
    private let now: () -> Date
    private let workspaceCenter: NotificationCenter
    private let fire: () -> Void
    private var timer: Timer?
    private var wake: NSObjectProtocol?
    private var clockChange: NotificationCenter.ObservationToken?
    private var zoneChange: NotificationCenter.ObservationToken?

    init(
        now: @escaping () -> Date,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        fire: @escaping () -> Void
    ) {
        self.now = now
        self.workspaceCenter = workspaceCenter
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
        // The typed workspace observer leaks one registration per arm/stop cycle on macOS 27.3.
        wake = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: NSWorkspace.shared, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.fire() } }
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
        if let wake { workspaceCenter.removeObserver(wake) }
        if let clockChange { NotificationCenter.default.removeObserver(clockChange) }
        if let zoneChange { NotificationCenter.default.removeObserver(zoneChange) }
        wake = nil
        clockChange = nil
        zoneChange = nil
    }
}
