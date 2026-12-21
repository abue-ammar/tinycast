import SwiftUI

struct FlightCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    let span: Int

    var body: some View {
        if let flight = widgets.flight, let route = flight.result.route {
            let summary = FlightSummary(
                route: route, number: flight.number, now: flight.now, calendar: .current, locale: .current)
            Button {
                widgets.activate(.flightTracker)
            } label: {
                FlightContent(flight: summary, span: span)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(summary.description)
            .accessibilityHint(widgets.primaryTitle(.flightTracker))
            .help(summary.description)
        } else {
            let status = widgets.flightStatus
            WidgetPlaceholder(
                kind: .flightTracker, status: status,
                help: widgets.flightNumber.map { $0.rawValue + " · " + status.title }
            )
            .accessibilityHint(widgets.primaryTitle(.flightTracker))
        }
    }
}

extension WidgetCoordinator {
    var flightStatus: WidgetStatus {
        guard let number = flightNumber else { return .addFlight }
        switch flight?.result {
        case .notFound:
            return WidgetStatus(
                title: String(localized: "Flight not found"),
                detail: String(localized: "Check the flight number"))
        case .unavailable:
            return .retry(String(localized: "Flight updates unavailable"))
        case .rateLimited:
            return WidgetStatus(title: String(localized: "Try again later"), detail: number.rawValue)
        default:
            return .loading(String(localized: "Looking up flight…"), detail: number.rawValue)
        }
    }
}

extension FlightRoute.Phase {
    var tint: Color {
        switch self {
        case .cancelled: Theme.Colors.destructive
        case .delayed: Theme.Colors.warning
        case .boarding, .inFlight, .landed: Theme.Colors.success
        default: Theme.Colors.textSecondary
        }
    }
}

struct FlightContent: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.colorScheme) private var scheme
    let flight: FlightSummary
    let span: Int

    var body: some View {
        Group {
            if span >= 8 { wide } else { compact }
        }
        .font(metrics.typography.rowTrailing)
        .monospacedDigit()
        .lineLimit(1)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            HStack(spacing: metrics.spacing.sm) {
                Text(flight.origin).layoutPriority(1)
                SymbolImage(name: "airplane", size: metrics.scaled(16))
                    .foregroundStyle(.secondary)
                Text(flight.destination).layoutPriority(1)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    Text(flight.number).font(metrics.typography.keyCap).foregroundStyle(.secondary)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            .font(metrics.typography.markdownHeading2)
            ViewThatFits(in: .horizontal) {
                if let extra = flight.extra, span >= 4 {
                    statusLine(flight.detail, extra: extra)
                }
                if let detail = flight.detail {
                    statusLine(detail)
                    if flight.delay != nil { statusLine(detail, showDelay: false) }
                }
                if let gate = flight.gate { statusLine(gate) }
                if flight.delay != nil { statusLine(nil) }
                status
            }
        }
    }

    private func statusLine(_ detail: String?, extra: String? = nil, showDelay: Bool = true) -> some View {
        HStack(spacing: metrics.spacing.xs) {
            status
            if let detail {
                separator
                Text(detail).foregroundStyle(.secondary)
            }
            if let extra {
                separator
                Text(extra).foregroundStyle(.secondary)
            }
            if showDelay { delay }
        }
    }

    private var wide: some View {
        HStack(spacing: metrics.spacing.xl) {
            endpoint(flight.origin, time: flight.departure, alignment: .leading)
            VStack(spacing: metrics.spacing.xs) {
                if let progress = flight.progress {
                    FlightProgress(value: progress)
                } else if flight.phase.beforeDeparture, let location = flight.location {
                    Text(location).fontWeight(.semibold)
                } else {
                    status
                }
                HStack(spacing: metrics.spacing.sm) {
                    Text(flight.number).foregroundStyle(.secondary)
                    if flight.progress != nil {
                        separator
                        Text(flight.remaining ?? flight.status).fontWeight(.medium)
                    } else if flight.phase.beforeDeparture, flight.location != nil {
                        separator
                        status
                    } else if let extra = flight.extra ?? flight.detail {
                        separator
                        Text(extra).foregroundStyle(.secondary)
                    }
                    delay
                }
            }
            .frame(maxWidth: .infinity)
            endpoint(flight.destination, time: flight.arrival, alignment: .trailing)
        }
    }

    private func endpoint(_ code: String, time: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: metrics.spacing.xxs) {
            Text(code).font(metrics.typography.markdownHeading2)
            if let time { Text(time).foregroundStyle(.secondary) }
        }
        .fixedSize()
    }

    private var status: some View {
        let alert = flight.phase == .cancelled || flight.phase == .delayed
        return Text(flight.status)
            .fontWeight(.semibold)
            .foregroundStyle(alert ? legible(flight.phase.tint) : .primary)
    }

    private func legible(_ tint: Color) -> Color {
        scheme == .light ? tint.mix(with: .primary, by: 0.34) : tint
    }

    @ViewBuilder private var delay: some View {
        if let delay = flight.delay {
            separator
            Text(delay).foregroundStyle(legible(Theme.Colors.warning)).fixedSize()
        }
    }

    private var separator: some View {
        Text(verbatim: "·").foregroundStyle(.tertiary)
    }
}

struct FlightProgress: View {
    @Environment(\.metrics) private var metrics
    let value: Double

    var body: some View {
        let size = metrics.scaled(14)
        GeometryReader { proxy in
            let x = max(0, proxy.size.width - size) * value
            HStack(spacing: 0) {
                Capsule().fill(.tint).frame(width: x, height: metrics.scaled(2))
                SymbolImage(name: "airplane", size: size)
                    .foregroundStyle(.tint)
                    .frame(width: size)
                Capsule().fill(Theme.Colors.border).frame(height: metrics.scaled(2))
            }
            .frame(height: size)
        }
        .frame(height: size)
        .accessibilityHidden(true)
    }
}
