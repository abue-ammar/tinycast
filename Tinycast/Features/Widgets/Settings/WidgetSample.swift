import SwiftUI

struct WidgetSample: View {
    @Environment(ExtensionCoordinator.self) private var extensions
    let kind: LauncherWidget
    var compact = false
    var span = 3

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 4) {
                    IconTile(symbol: kind.symbol, tint: kind.tint).frame(width: 22, height: 22)
                    Text(kind.title(in: extensions)).font(.caption)
                }
            } else if kind.isGraph {
                WidgetGraph(kind: kind, points: Self.samples, span: 3)
            } else {
                sample
            }
        }
        .lineLimit(1)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
        .background(Theme.Colors.controlSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var sample: some View {
        switch kind {
        case .extensionCommand:
            example(String(localized: "Design review"), String(localized: "Reading list"))
        case .aiUsage:
            UsageIndicator(
                reading: .init(
                    provider: .claude,
                    window: .init(
                        id: "five_hour", title: PlanUsage.windowTitle(minutes: 300), usedPercent: 38,
                        duration: PlanUsage.fiveHours, resetsAt: nil),
                    status: nil),
                style: .single)
        case .worldClocks:
            VStack(spacing: 3) {
                clock("London", time: "09:00")
                clock("Tokyo", time: "18:00")
                clock("New York", time: "04:00")
            }
            .font(.callout)
        case .weather:
            HStack {
                SymbolImage(name: kind.symbol, size: 27).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: "Dhaka").font(Theme.Typography.bar)
                    Text(verbatim: "24 °C").font(Theme.Typography.panelTitle)
                }
                Spacer(minLength: 0)
            }
        case .flightTracker:
            if let number = FlightNumber(rawValue: "BA282") {
                let now = Date(timeIntervalSince1970: 1_797_386_400)
                let route = FlightRoute(
                    status: "inFlight",
                    origin: .init(iata: "LAX", timeZone: "America/Los_Angeles"),
                    destination: .init(iata: "LHR", timeZone: "Europe/London"),
                    scheduledDeparture: now.addingTimeInterval(-14400),
                    scheduledArrival: now.addingTimeInterval(22500))
                FlightContent(
                    flight: FlightSummary(
                        route: route, number: number, now: now, calendar: .current, locale: .current),
                    span: span)
            }
        case .agenda: example("15:20", String(localized: "Design review"))
        case .notes: example(String(localized: "Weekend plans"), String(localized: "Reading list"))
        case .chatSessions: example(String(localized: "Design review"), String(localized: "Replying"))
        case .nowPlaying:
            PlaybackContent(
                track: .init(
                    target: .init(player: .music, pid: 0), title: "Nocturne", artist: "Frédéric Chopin",
                    playing: true, position: 28, duration: 100, observed: .distantPast),
                active: false, span: 3
            ) { _ in }
        case .cpu, .network, .memory: EmptyView()
        }
    }

    private func example(_ first: String, _ second: String) -> some View {
        HStack {
            IconTile(symbol: kind.symbol, tint: kind.tint).frame(width: 28, height: 28)
            lines(first, second)
        }
    }

    private func lines(_ first: String, _ second: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(first).fontWeight(.medium)
            Text(second).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clock(_ name: String, time: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(time).monospacedDigit()
        }
    }

    private static let samples: [WidgetMetrics] = {
        let start = ContinuousClock.now
        var previous: WidgetCounters?
        var busy: UInt32 = 0
        var download: UInt64 = 0
        var upload: UInt64 = 0
        return (0...WidgetHistory.seconds).map { second in
            let t = Double(second)
            let pulse = pow(sin(t / 7), 8)
            busy += UInt32(20 + 12 * sin(t) + 58 * pulse)
            download += UInt64(350_000 + 320_000 * sin(2 * t) + 3_000_000 * pulse)
            upload += UInt64(170_000 + 130_000 * cos(3 * t) + 2_000_000 * pow(cos(t / 5), 8))
            let total: UInt64 = 16 << 30
            let used = UInt64(Double(total) * (0.47 + t / 290 + 0.04 * cos(t / 2)))
            let current = WidgetCounters(
                time: start + .seconds(second),
                cpu: .init(user: busy, system: 0, idle: UInt32((second + 1) * 100) - busy, nice: 0),
                memory: .init(used: used, total: total), links: [1: .init(received: download, sent: upload)])
            defer { previous = current }
            return WidgetMetrics(current, since: previous)
        }
    }()
}
