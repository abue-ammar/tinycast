import SwiftUI

struct FlightDetailsView: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var asleep = false

    private struct Request: Equatable {
        let number: FlightNumber?
        let revision: Int
    }

    var body: some View {
        let active = palette.isVisible && palette.mode == .flightDetails && !asleep
        let number = active ? widgets.flightNumber : nil
        let center = NSWorkspace.shared.notificationCenter
        ZStack {
            if let flight = widgets.flight, let route = flight.result.route {
                let summary = FlightSummary(
                    route: route, number: flight.number, now: flight.now, calendar: .current, locale: .current
                )
                let path = active ? FlightPath(route: route, at: flight.now) : nil
                HStack(spacing: metrics.spacing.xxl) {
                    if let path {
                        FlightMap(path: path, flight: summary)
                            .clipShape(RoundedRectangle(cornerRadius: metrics.radius.card))
                    }
                    FlightInformation(
                        route: route, flight: summary, refreshing: widgets.flightTracker.loading
                    )
                    .frame(width: path == nil ? nil : metrics.scaled(304))
                }
                .padding(.horizontal, metrics.spacing.xxl)
                .padding(.vertical, metrics.spacing.lg)
            } else {
                EmptyResults(
                    text: widgets.flightStatus.title, detail: number?.rawValue,
                    systemImage: LauncherWidget.flightTracker.symbol)
            }
        }
        .onReceive(center.publisher(for: NSWorkspace.willSleepNotification)) { _ in asleep = true }
        .onReceive(center.publisher(for: NSWorkspace.didWakeNotification)) { _ in asleep = false }
        .task(id: Request(number: number, revision: widgets.flightTracker.revision)) {
            if let number { await widgets.observeFlight(number, in: .flightDetails) }
        }
    }
}

struct FlightInformation: View {
    @Environment(\.metrics) private var metrics
    let route: FlightRoute
    let flight: FlightSummary
    let refreshing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.md) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(flight.number).font(metrics.typography.calcResult.weight(.semibold)).fixedSize()
                    Spacer(minLength: 0)
                    if refreshing { ProgressView().controlSize(.small) }
                    badge(flight.phase.title, tint: flight.phase.tint)
                    if let delay = flight.delay { badge(delay, tint: Theme.Colors.warning) }
                }
                Divider()
                HStack(alignment: .top, spacing: metrics.spacing.md) {
                    endpoint(route.origin, alignment: .leading)
                    SymbolImage(name: "airplane", size: metrics.scaled(17))
                        .foregroundStyle(.secondary)
                    endpoint(route.destination, alignment: .trailing)
                }
                if let progress = flight.progress {
                    HStack(spacing: metrics.spacing.md) {
                        FlightProgress(value: progress)
                        if let remaining = flight.remaining {
                            Text(remaining).font(metrics.typography.bar).fixedSize()
                        }
                    }
                }
                Divider()
                if let departure = route.departure {
                    field("Departure", route.origin.timestamp(departure, calendar: .current))
                }
                if let arrival = route.arrival {
                    field("Arrival", route.destination.timestamp(arrival, calendar: .current))
                }
                HStack(spacing: metrics.spacing.xxl) {
                    if let duration = route.duration {
                        field("Duration", FlightRoute.durationText(duration, locale: .current))
                    }
                    if let distance = route.distanceKm, distance >= 0 {
                        let length = Measurement(value: distance, unit: UnitLength.kilometers)
                        field(
                            "Distance",
                            length.formatted(
                                .measurement(
                                    width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0)))))
                    }
                }
                if let aircraft = route.aircraft, !aircraft.title.isEmpty {
                    field("Aircraft", aircraft.title)
                }
                if let date = route.retrievedAt {
                    let time = date.formatted(date: .abbreviated, time: .shortened)
                    Text("Updated \(time)").font(metrics.typography.keyCap).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, metrics.spacing.md)
            .padding(.trailing, metrics.spacing.md)
            .hideNativeScrollers()
        }
        .overflowFade(includingTop: true)
        .thinScrollbar()
    }

    private func endpoint(_ airport: FlightRoute.Airport, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: metrics.spacing.xxs) {
            Text(airport.code).font(metrics.typography.markdownHeading1)
            if let name = airport.name { Text(name).foregroundStyle(.secondary).lineLimit(2) }
            if let location = airport.facilities {
                Text(location).font(metrics.typography.keyCap).fontWeight(.medium)
            }
        }
        .font(metrics.typography.rowTrailing)
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }

    private func field(_ label: LocalizedStringResource, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
            Text(label).font(metrics.typography.keyCap).foregroundStyle(.secondary)
            Text(value).font(metrics.typography.rowTitle)
        }
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(metrics.typography.disclosure)
            .padding(.horizontal, metrics.spacing.sm)
            .padding(.vertical, metrics.spacing.xxs)
            .background(tint.opacity(0.18), in: Capsule())
    }
}
