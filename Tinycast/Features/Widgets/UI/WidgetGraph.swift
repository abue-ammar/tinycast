import SwiftUI

struct WidgetGraph: View {
    @Environment(\.metrics) private var metrics
    let kind: LauncherWidget
    let points: [WidgetMetrics]
    let span: Int

    var body: some View {
        VStack(spacing: metrics.spacing.xs) {
            HStack(spacing: metrics.spacing.xs) {
                if kind == .network {
                    rate(points.last?.rates?.down, download: true)
                    Spacer(minLength: 0)
                    rate(points.last?.rates?.up, download: false)
                } else {
                    SymbolImage(name: kind.symbol, size: metrics.scaled(12))
                        .foregroundStyle(.secondary)
                    (kind == .cpu ? Text("CPU") : Text("Memory")).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if kind == .cpu, let cpu = points.last?.cpu {
                        if span > 4 {
                            Text("User \(percent(cpu.user))").foregroundStyle(.secondary)
                            Text("System \(percent(cpu.system))").foregroundStyle(.secondary)
                        }
                        Text(percent(cpu.total)).fontWeight(.medium)
                    } else if kind == .memory, let memory = points.last?.memory {
                        if span > 4 {
                            Text(percent(memory.fraction)).foregroundStyle(.secondary)
                            Text(memorySize(memory.used) + " / " + memorySize(memory.total))
                        } else {
                            Text(memorySize(memory.used)).fontWeight(.medium)
                        }
                    } else {
                        Text(verbatim: "—")
                    }
                }
            }
            .font(metrics.typography.keyCap).monospacedDigit().lineLimit(1)
            Chart(kind: kind, points: points)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    private func memorySize(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .memory, allowedUnits: [.mb, .gb, .tb]))
    }

    private func rate(_ bytes: Double?, download: Bool) -> some View {
        let label = download ? String(localized: "Download") : String(localized: "Upload")
        let value = bytes.map {
            Int64(min($0, Double(Int64.max).nextDown)).formatted(
                .byteCount(style: .file, spellsOutZero: false))
        }
        return HStack(spacing: metrics.spacing.xxs) {
            SymbolImage(name: download ? "arrow.down" : "arrow.up", size: metrics.scaled(11))
                .foregroundStyle(download ? Color.blue : Color.orange)
                .accessibilityLabel(label)
            if span > 4 { Text(label).foregroundStyle(.secondary) }
            Text(verbatim: value.map { $0 + "/s" } ?? "—")
        }
        .minimumScaleFactor(0.85)
    }

    private struct Chart: View {
        @Environment(\.colorScheme) private var scheme
        let kind: LauncherWidget
        let points: [WidgetMetrics]

        var body: some View {
            Canvas { context, size in
                guard let end = points.last?.time else { return }
                let height = size.height - 3
                let width = size.width - 3
                let base = kind == .network ? size.height / 2 : height + 1.5
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: base))
                axis.addLine(to: CGPoint(x: size.width, y: base))
                context.stroke(axis, with: .color(.secondary.opacity(0.3)), lineWidth: 1)

                func plot(_ color: Color, scale: Double, value: (WidgetMetrics) -> Double?) {
                    var path = Path()
                    var area = Path()
                    var last: CGPoint?
                    for sample in points {
                        if sample.startsSegment { last = nil }
                        guard let value = value(sample) else {
                            last = nil
                            continue
                        }
                        let seconds = sample.time.duration(to: end) / .seconds(WidgetHistory.seconds)
                        let point = CGPoint(x: 1.5 + (1 - seconds) * width, y: base - value * scale)
                        if let last {
                            path.addLine(to: point)
                            area.move(to: CGPoint(x: last.x, y: base))
                            area.addLine(to: last)
                            area.addLine(to: point)
                            area.addLine(to: CGPoint(x: point.x, y: base))
                            area.closeSubpath()
                        } else {
                            path.move(to: point)
                        }
                        last = point
                    }
                    context.fill(area, with: .color(color.opacity(0.15)))
                    context.stroke(
                        path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    if let last {
                        let dot = CGRect(x: last.x - 1.5, y: last.y - 1.5, width: 3, height: 3)
                        context.fill(Path(ellipseIn: dot), with: .color(color))
                    }
                }

                switch kind {
                case .network:
                    let peak = points.reduce(1.0) { max($0, $1.rates?.down ?? 0, $1.rates?.up ?? 0) }
                    plot(.blue, scale: height / (2 * peak)) { $0.rates?.down }
                    plot(.orange, scale: -height / (2 * peak)) { $0.rates?.up }
                case .cpu: plot(scheme == .dark ? .mint : .teal, scale: height) { $0.cpu?.total }
                case .memory: plot(.purple, scale: height) { $0.memory?.fraction }
                default: break
                }
            }
        }
    }
}
