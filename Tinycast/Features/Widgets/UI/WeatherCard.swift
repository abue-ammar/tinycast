import SwiftUI

struct WeatherCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    let active: Bool

    var body: some View {
        if active {
            TimelineView(.everyMinute) { context in conditions(at: context.date) }
        } else {
            conditions(at: Date())
        }
    }

    @ViewBuilder
    private func conditions(at now: Date) -> some View {
        if let forecast = widgets.forecast, forecast.place == widgets.settings.weatherPlace,
            let zone = TimeZone(identifier: forecast.place.zone),
            !forecast.remaining(at: now).isEmpty
        {
            let hours = widgets.visible(Array(forecast.remaining(at: now)), for: .weather)
            HStack(spacing: metrics.spacing.sm) {
                if let first = hours.first {
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            widgets.activate(.weather)
                        } label: {
                            HStack(spacing: metrics.spacing.sm) {
                                SymbolImage(name: first.symbol, size: metrics.scaled(22))
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(forecast.place.city).fontWeight(.medium)
                                    HStack(spacing: metrics.spacing.xs) {
                                        temperature(first).font(metrics.typography.panelTitle).fixedSize()
                                        if first.date > now {
                                            time(first, zone: zone)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        Button {
                            widgets.openURL(WeatherService.attribution)
                        } label: {
                            HStack(spacing: metrics.spacing.xxs) {
                                if widgets.weatherFailed {
                                    SymbolImage(name: "exclamationmark.triangle", size: metrics.scaled(10))
                                        .foregroundStyle(.orange)
                                }
                                Text(verbatim: "MET Norway ↗")
                                if widgets.capacity(.weather) > 1 {
                                    Text(forecast.fetched, style: .relative)
                                }
                            }
                            .font(metrics.typography.compactKeyCap)
                            .foregroundStyle(.secondary)
                        }
                        .tooltip(forecast.fetched.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                if hours.count > 1 {
                    Divider()
                    Button {
                        widgets.activate(.weather)
                    } label: {
                        HStack(spacing: metrics.spacing.xs) {
                            ForEach(hours.dropFirst()) { hour in
                                VStack(spacing: metrics.spacing.xxs) {
                                    time(hour, zone: zone)
                                    SymbolImage(name: hour.symbol, size: metrics.scaled(14))
                                    temperature(hour).font(metrics.typography.keyCap)
                                }
                                .frame(width: metrics.scaled(51))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
            .buttonStyle(.plain)
            .monospacedDigit()
        } else {
            WidgetPlaceholder(
                kind: .weather,
                detail: widgets.weatherFailed ? String(localized: "Retry") : String(localized: "Loading…"))
        }
    }

    private func time(_ hour: WidgetForecast.Hour, zone: TimeZone) -> some View {
        Text(CalcTimeZone.clockString(hour.date, zone: zone, calendar: .current))
            .font(metrics.typography.compactKeyCap).foregroundStyle(.secondary)
    }

    private func temperature(_ hour: WidgetForecast.Hour) -> Text {
        let temperature = Measurement(value: hour.celsius, unit: UnitTemperature.celsius)
        return Text(temperature, format: .measurement(width: .abbreviated, usage: .weather))
    }
}
