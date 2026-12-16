import SwiftUI

struct UsageCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics

    var body: some View {
        let readings = widgets.visible(widgets.usage, for: .aiUsage)
        if readings.isEmpty {
            WidgetPlaceholder(kind: .aiUsage, detail: widgets.usageMessage)
        } else {
            HStack(spacing: metrics.spacing.md) {
                ForEach(readings) { reading in
                    let window = reading.window
                    HStack(spacing: metrics.spacing.sm) {
                        UsageRing(fraction: window.fraction, level: window.level)
                        VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                            HStack(spacing: metrics.spacing.xxs) {
                                Text(reading.provider.title).fontWeight(.medium)
                                if let status = reading.status {
                                    SymbolImage(
                                        name: "exclamationmark.triangle.fill", size: metrics.scaled(11)
                                    )
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel(status).tooltip(status)
                                }
                            }
                            Text(window.title).foregroundStyle(.secondary)
                            if let reset = window.resetsAt {
                                Text(reset, style: .relative)
                                    .tooltip(reset.formatted(date: .abbreviated, time: .shortened))
                                    .font(metrics.typography.keyCap).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { widgets.activate(.aiUsage) }
        }
    }
}

struct UsageRing: View {
    @Environment(\.metrics) private var metrics
    let fraction: Double
    let level: PlanUsage.Level

    var body: some View {
        let color = level == .normal ? Color.accentColor : level == .high ? Color.orange : Color.red
        let width = metrics.scaled(3)
        ZStack {
            Circle().stroke(Theme.Colors.controlSurface, lineWidth: width)
            Circle().trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(fraction, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().font(metrics.typography.disclosure)
        }
        .frame(width: metrics.scaled(42), height: metrics.scaled(42))
    }
}

struct PlayerCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    let active: Bool
    let span: Int

    var body: some View {
        let state = widgets.player
        if case .track(let track) = state {
            HStack(spacing: metrics.spacing.sm) {
                IconTile(
                    symbol: LauncherWidget.nowPlaying.symbol,
                    tint: track.target.player == .spotify ? .green : .pink
                )
                .frame(width: metrics.size.rowIcon, height: metrics.size.rowIcon)
                .accessibilityLabel(track.target.player.name)
                VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                    Text(track.title).fontWeight(.medium)
                    Text(track.artist).foregroundStyle(.secondary).font(metrics.typography.keyCap)
                    if span >= 6, track.duration > 0 {
                        if active && track.playing {
                            TimelineView(.periodic(from: track.observed, by: 1)) { context in
                                progress(track, at: context.date)
                            }
                        } else {
                            progress(track, at: track.observed)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { widgets.performPlayerAction(state, .toggle) }
                .tooltip([track.title, track.artist].joined(separator: " · "))
                HStack(spacing: metrics.spacing.xs) {
                    if span >= 6 {
                        transport(state, .previous, "backward.fill", String(localized: "Previous Track"))
                    }
                    transport(
                        state, .toggle, track.playing ? "pause.fill" : "play.fill",
                        widgets.primaryTitle(.nowPlaying))
                    if span >= 6 {
                        transport(state, .next, "forward.fill", String(localized: "Next Track"))
                    }
                }
                .fixedSize()
            }
        } else {
            let detail = [state.target?.player.name, widgets.primaryTitle(.nowPlaying)].compactMap { $0 }
            WidgetPlaceholder(kind: .nowPlaying, detail: detail.joined(separator: " · "))
        }
    }

    private func progress(_ track: PlayerService.Track, at date: Date) -> some View {
        let elapsed = track.elapsed(at: date)
        return HStack(spacing: metrics.spacing.sm) {
            ProgressView(value: elapsed, total: track.duration).controlSize(.mini)
            if span > 6 {
                Text(Duration.seconds(track.duration - elapsed), format: .time(pattern: .minuteSecond))
                    .monospacedDigit().font(metrics.typography.keyCap).foregroundStyle(.secondary)
            }
        }
    }

    private func transport(
        _ state: PlayerService.State, _ command: PlayerService.Command, _ symbol: String, _ title: String
    ) -> some View {
        Button {
            widgets.performPlayerAction(state, command)
        } label: {
            SymbolImage(name: symbol, size: metrics.scaled(14))
                .frame(width: metrics.scaled(24), height: metrics.scaled(28))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(title)
        .accessibilityLabel(title)
    }
}
