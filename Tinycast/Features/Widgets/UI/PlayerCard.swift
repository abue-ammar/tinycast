import SwiftUI

struct PlayerCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    let active: Bool
    let span: Int

    var body: some View {
        let state = widgets.player
        if let track = state.track {
            PlaybackContent(track: track, active: active, span: span, artwork: widgets.playback.artwork) {
                widgets.performPlayerAction(state, $0)
            }
        } else if state == .loading {
            LoadingResults()
        } else if state == .idle {
            WidgetPlaceholder(kind: .nowPlaying, status: .idle)
        } else if let target = state.target {
            WidgetPlaceholder(
                kind: .nowPlaying,
                status: WidgetStatus(title: target.player.name, detail: widgets.primaryTitle(.nowPlaying)))
        }
    }
}

struct PlaybackContent: View {
    @Environment(\.metrics) private var metrics
    let track: PlayerService.Track
    let active: Bool
    let span: Int
    var artwork: CGImage?
    let perform: (PlayerService.Command) -> Void

    private var toggleTitle: String {
        guard track.commands.contains(.toggle) else { return String(localized: "Open") }
        return track.playing ? String(localized: "Pause") : String(localized: "Play")
    }

    var body: some View {
        HStack(spacing: metrics.spacing.md) {
            if span > 3 && !track.commands.isEmpty {
                HStack(spacing: metrics.spacing.xxs) {
                    if span >= 6 && track.commands.contains(.previous) {
                        transport(.previous, "backward.fill", String(localized: "Previous Track"))
                    }
                    if track.commands.contains(.toggle) { transport(.toggle, toggleSymbol, toggleTitle) }
                    if span >= 6 && track.commands.contains(.next) {
                        transport(.next, "forward.fill", String(localized: "Next Track"))
                    }
                }
                .fixedSize()
            }
            Button {
                perform(.toggle)
            } label: {
                HStack(spacing: metrics.spacing.md) {
                    VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                        HStack(spacing: metrics.spacing.xs) {
                            if span == 3 && track.commands.contains(.toggle) {
                                SymbolImage(name: toggleSymbol, size: metrics.scaled(11))
                            }
                            Text(track.artist).foregroundStyle(.secondary)
                        }
                        .font(metrics.typography.rowTrailing)
                        Text(track.title)
                            .font(metrics.typography.bar)
                            .lineLimit(span == 4 ? 2 : 1)
                            .multilineTextAlignment(.leading)
                        if span >= 6 { timeline }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PlayerArtwork(target: track.target, artwork: artwork)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel([track.title, track.artist, toggleTitle].joined(separator: " · "))
            .help([track.title, track.artist].joined(separator: " · "))
        }
        .buttonStyle(.plain)
    }

    private var toggleSymbol: String { track.playing ? "pause.fill" : "play.fill" }

    @ViewBuilder private var timeline: some View {
        if track.duration > 0 {
            if active && track.playing {
                TimelineView(.periodic(from: track.observed, by: 1)) { context in
                    progress(at: context.date)
                }
            } else {
                progress(at: track.observed)
            }
        } else if let progress = track.previewProgress {
            progressBar(progress)
        }
    }

    private func progress(at date: Date) -> some View {
        let elapsed = track.elapsed(at: date)
        return HStack(spacing: metrics.spacing.sm) {
            progressBar(elapsed / track.duration)
            if span > 6 {
                Text(Duration.seconds(track.duration - elapsed), format: .time(pattern: .minuteSecond))
                    .monospacedDigit().font(metrics.typography.keyCap).foregroundStyle(.secondary)
            }
        }
    }

    private func progressBar(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            Capsule().fill(Theme.Colors.textPrimary.opacity(0.15))
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.Colors.textSecondary).frame(width: proxy.size.width * fraction)
                }
        }
        .frame(height: metrics.scaled(2))
        .padding(.vertical, metrics.spacing.xxs)
    }

    private func transport(
        _ command: PlayerService.Command, _ symbol: String, _ title: String
    ) -> some View {
        Button {
            perform(command)
        } label: {
            SymbolImage(name: symbol, size: metrics.scaled(command == .toggle ? 17 : 13))
                .frame(width: metrics.scaled(24), height: metrics.scaled(30))
                .contentShape(Rectangle())
        }
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct PlayerArtwork: View {
    @Environment(\.metrics) private var metrics
    let target: PlayerService.Target
    let artwork: CGImage?

    private var icon: NSImage? {
        guard target.pid > 0 else { return nil }
        IconCache.observeStyle()
        return NSRunningApplication(processIdentifier: target.pid)?.icon
    }

    var body: some View {
        Group {
            if let artwork {
                Image(decorative: artwork, scale: 2)
                    .resizable().scaledToFill()
            } else if let icon {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                IconTile(
                    symbol: LauncherWidget.nowPlaying.symbol,
                    tint: target.player == .spotify ? .green : .pink)
            }
        }
        .frame(width: metrics.scaled(44), height: metrics.scaled(44))
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.menu, style: .continuous))
        .accessibilityHidden(true)
    }
}
