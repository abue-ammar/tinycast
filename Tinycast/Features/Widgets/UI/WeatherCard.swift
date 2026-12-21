import CalculatorEngine
import SwiftUI

struct WeatherCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    let active: Bool

    var body: some View {
        if active {
            TimelineView(.everyMinute) { _ in conditions }
        } else {
            conditions
        }
    }

    @ViewBuilder
    private var conditions: some View {
        // A new forecast can be newer than the timeline's last minute boundary.
        let now = Date()
        if let forecast = widgets.forecast, forecast.place == widgets.settings.weatherPlace,
            let zone = TimeZone(identifier: forecast.place.zone),
            !forecast.remaining(at: now).isEmpty
        {
            let hours = widgets.visible(Array(forecast.remaining(at: now)), for: .weather)
            let updated = forecast.fetched.formatted(date: .abbreviated, time: .shortened)
            Button {
                widgets.activate(.weather)
            } label: {
                HStack(spacing: metrics.spacing.md) {
                    if let first = hours.first {
                        SymbolImage(name: first.symbol, size: metrics.scaled(27))
                            .foregroundStyle(
                                first.condition.hasPrefix("clearsky_day") ? Color.orange : .primary)
                        VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                            HStack(spacing: metrics.spacing.xs) {
                                Text(forecast.place.city).font(metrics.typography.bar)
                                if widgets.weatherFailed {
                                    SymbolImage(
                                        name: "exclamationmark.triangle.fill", size: metrics.scaled(11)
                                    )
                                    .foregroundStyle(.orange)
                                }
                            }
                            HStack(spacing: metrics.spacing.xs) {
                                temperature(first).font(metrics.typography.panelTitle).fixedSize()
                                if first.date > now { time(first, zone: zone) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if hours.count > 1 {
                        Divider()
                        ForEach(hours.dropFirst()) { hour in
                            VStack(spacing: metrics.spacing.xxs) {
                                time(hour, zone: zone)
                                SymbolImage(name: hour.symbol, size: metrics.scaled(14))
                                temperature(hour).font(metrics.typography.keyCap)
                            }
                            .frame(width: metrics.scaled(49))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .monospacedDigit()
            .accessibilityHint(widgets.primaryTitle(.weather))
            .help("Updated \(updated)")
        } else if widgets.weatherFailed {
            WidgetPlaceholder(kind: .weather, status: .retry(String(localized: "Weather unavailable")))
        } else {
            WidgetPlaceholder(kind: .weather, status: .loading(LauncherWidget.weather.title))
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
