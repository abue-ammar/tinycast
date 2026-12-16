import SwiftUI

struct UsageCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics

    var body: some View {
        let all = widgets.usage
        let readings = widgets.visible(all, for: .aiUsage)
        if readings.isEmpty {
            WidgetPlaceholder(kind: .aiUsage, detail: widgets.usageMessage)
        } else {
            Button {
                widgets.activate(.aiUsage)
            } label: {
                Group {
                    if all.count > 4 {
                        WidgetColumns(items: readings, rows: 2) { reading in
                            UsageIndicator(reading: reading, style: .row)
                        }
                    } else {
                        HStack(spacing: metrics.spacing.md) {
                            ForEach(readings) { reading in
                                UsageIndicator(
                                    reading: reading, style: readings.count == 1 ? .single : .gauge)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(widgets.primaryTitle(.aiUsage))
        }
    }
}

struct UsageIndicator: View {
    enum Style { case single, gauge, row }

    @Environment(\.metrics) private var metrics
    let reading: WidgetCoordinator.UsageReading
    let style: Style

    private var window: PlanUsage.Window { reading.window }
    private var percent: String { PlanUsageFormat.percent(window.usedPercent, locale: .current) }

    var body: some View {
        let detail = self.detail
        HStack(spacing: metrics.spacing.sm) {
            if style == .row {
                logo
                Text(window.title)
                Spacer(minLength: 0)
                Text(percent).monospacedDigit().foregroundStyle(tint).fixedSize()
            } else {
                gauge
                VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                    Group {
                        if style == .single { Text("\(percent) used") } else { Text(percent) }
                    }
                    .font(metrics.typography.bar)
                    .monospacedDigit()
                    Text(window.title).font(metrics.typography.rowTrailing).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail)
        .floatingTooltip(detail, edge: .bottom)
    }

    private var detail: String {
        let reset = window.resetsAt.map { date in
            let time = date.formatted(date: .abbreviated, time: .shortened)
            return String(localized: "Resets \(time)")
        }
        return [
            reading.provider.title, window.title, String(localized: "\(percent) used"), reset, reading.status
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }

    private var tint: Color {
        window.level == .normal ? Theme.Colors.textPrimary : window.level.tint
    }

    private var gauge: some View {
        let width = metrics.scaled(2.5)
        return ZStack {
            Circle().strokeBorder(Theme.Colors.textPrimary.opacity(0.14), lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: window.fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            logo
        }
        .frame(width: metrics.scaled(32), height: metrics.scaled(32))
    }

    private var logo: some View {
        Image(reading.provider.brand.assetName)
            .resizable().scaledToFit()
            .frame(width: metrics.scaled(15), height: metrics.scaled(15))
            .overlay(alignment: .bottomTrailing) {
                if reading.status != nil {
                    SymbolImage(name: "exclamationmark.circle.fill", size: metrics.scaled(10))
                        .foregroundStyle(Theme.Colors.warning)
                        .background(.background, in: Circle())
                        .offset(x: metrics.spacing.xs, y: metrics.spacing.xxs)
                }
            }
    }
}
