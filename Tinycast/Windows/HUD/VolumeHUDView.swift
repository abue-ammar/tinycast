import SwiftUI

struct VolumeHUDView: View {
    @MainActor
    @Observable
    final class State {
        var audio: SystemActionFeedback.Audio = .output(level: 0, muted: false)
    }

    let state: State
    @Environment(\.metrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.spacing.lg) {
            switch state.audio {
            case .output(let level, let muted):
                SymbolImage(
                    name: VolumeLevel.symbol(level: level, muted: muted), size: metrics.size.dialogIcon
                )
                .foregroundStyle(Color.primary)
                outputLevel(level, muted: muted)
            case .microphone(let muted):
                SymbolImage(
                    name: muted ? SystemActionCatalog.action(id: .toggleMicrophoneMute).sfSymbol : "mic.fill",
                    size: metrics.size.dialogIcon
                )
                .foregroundStyle(muted ? Theme.Colors.destructive : Color.primary)
                .accessibilityHidden(true)
                Text(muted ? String(localized: "Microphone Muted") : String(localized: "Microphone Unmuted"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .font(metrics.typography.rowTrailing)
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.vertical, metrics.spacing.xxl)
        .padding(.horizontal, metrics.spacing.xl)
        .frame(width: metrics.size.hudWidth, height: metrics.size.hudHeight)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.dialog, style: .continuous))
        .panelEntrance()
        .animation(.easeOut(duration: Theme.Duration.exit), value: state.audio)
    }

    private func outputLevel(_ level: Double, muted: Bool) -> some View {
        let fill = muted ? 0 : VolumeLevel.clamped(level)
        return HStack(spacing: metrics.spacing.md) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.Colors.controlSurface)
                    Capsule()
                        .fill(Theme.Colors.textPrimary.opacity(muted ? 0.35 : 0.85))
                        .frame(width: geometry.size.width * fill)
                }
            }
            .frame(height: metrics.size.volumeTrackHeight)
            // Muted prints the word: the bar is empty, and a number would contradict it.
            Text(muted ? String(localized: "Muted") : VolumeLevel.percentage(level, locale: .current))
                .monospacedDigit()
                .frame(width: metrics.size.volumeReadout, alignment: .trailing)
        }
    }
}
