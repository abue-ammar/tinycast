import Foundation
import Observation

@MainActor
@Observable
final class ExtensionWidgetSession {
    struct Snapshot {
        let rows: [ExtensionUI.Widget.Row]
        let updated: Date
    }

    let bundle: ExtensionBundle
    private(set) var snapshot: Snapshot?
    private(set) var failed = false
    @ObservationIgnored private(set) var run: ExtensionSession?
    private let interval: ExtensionManifest.Interval
    private let now: () -> Date
    private let launch: () -> ExtensionSession?
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(
        bundle: ExtensionBundle, interval: ExtensionManifest.Interval,
        now: @escaping () -> Date = Date.init, launch: @escaping () -> ExtensionSession?
    ) {
        self.bundle = bundle
        self.interval = interval
        self.now = now
        self.launch = launch
    }

    isolated deinit { stop() }

    func setVisible(_ visible: Bool) {
        guard visible != self.visible else { return }
        self.visible = visible
        if visible { schedule() } else { stop() }
    }

    func invalidate() {
        stop()
        snapshot = nil
        failed = false
        lastAttempt = nil
        if visible { refresh() }
    }

    private func stop() {
        timer?.cancel()
        timer = nil
        run?.onWidget = nil
        run?.invalidate(.closed)
        run = nil
    }

    private func schedule() {
        guard visible else { return }
        guard let lastAttempt else { return refresh() }
        let delay = ExtensionRefreshScheduler.remaining(interval, since: lastAttempt, now: now())
        guard delay > .zero else { return refresh() }
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay, tolerance: delay / 10)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func refresh() {
        guard visible, run == nil else { return }
        timer?.cancel()
        timer = nil
        lastAttempt = nil
        failed = false
        guard let session = launch(), session.state != .gone else { return receive(nil) }
        run = session
        session.onWidget = { [weak self, weak session] widget in
            guard let self, let session, run === session else { return }
            receive(widget)
        }
    }

    private func receive(_ widget: ExtensionUI.Widget?) {
        run = nil
        let date = now()
        snapshot = widget.map { Snapshot(rows: $0.rows, updated: date) }
        failed = widget == nil
        lastAttempt = date
        schedule()
    }
}
