import SwiftUI

struct PlayerCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    let active: Bool
    let span: Int

    var body: some View {
        let state = widgets.player
        if let track = state.track {
            PlaybackContent(track: track, active: active, span: span) {
                widgets.performPlayerAction(state, $0)
            }
        } else {
            let detail = [state.target?.player.name, widgets.primaryTitle(.nowPlaying)].compactMap { $0 }
            WidgetPlaceholder(kind: .nowPlaying, detail: detail.joined(separator: " · "))
        }
    }
}

struct PlaybackContent: View {
    @Environment(\.metrics) private var metrics
    let track: PlayerService.Track
    let active: Bool
    let span: Int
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
                    PlayerArtwork(track: track, active: active)
                        .id(track.recording)

                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel([track.title, track.artist, toggleTitle].joined(separator: " · "))
            .floatingTooltip([track.title, track.artist].joined(separator: " · "), edge: .bottom)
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
        .floatingTooltip(title, edge: .bottom)
        .accessibilityLabel(title)
    }
}

private struct PlayerArtwork: View {
    @Environment(\.metrics) private var metrics
    @State private var artwork: CGImage?
    @State private var icon: NSImage?
    let track: PlayerService.Track
    let active: Bool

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
                    tint: track.target.player == .spotify ? .green : .pink)
            }
        }
        .frame(width: metrics.scaled(44), height: metrics.scaled(44))
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.menu, style: .continuous))
        .accessibilityHidden(true)
        .task(id: active ? track.artworkID ?? "" : nil) {
            artwork = nil
            guard active else { return }
            icon = NSRunningApplication(processIdentifier: track.target.pid)?.icon
            let cover = await PlayerService.artwork(for: track)
            guard !Task.isCancelled else { return }
            artwork = cover
        }
    }
}
