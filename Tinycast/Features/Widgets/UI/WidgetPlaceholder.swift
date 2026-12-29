import SwiftUI

struct WidgetPlaceholder: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    let kind: LauncherWidget
    let status: WidgetStatus
    var help: String?

    var body: some View {
        if status.icon == .loading {
            LoadingResults().accessibilityLabel(status.title + " · " + status.detail)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        let side = metrics.scaled(14)
        return HStack(spacing: metrics.spacing.lg) {
            if status.icon == .play {
                SymbolImage(
                    name: "play.circle.fill", size: metrics.scaled(21), monochrome: true, fitsBounds: true
                )
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(status.title)
                    .fontWeight(.regular)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.trailing, status.icon == .corner ? side + metrics.spacing.xxs : 0)
                Text(status.detail)
            }
            .font(metrics.typography.sectionHeader)
            .minimumScaleFactor(0.85)
            .allowsTightening(true)
        }
        .foregroundStyle(Theme.Colors.textPrimary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if status.icon == .corner {
                IconTile(kind.icon(in: widgets.core.extensionCoordinator))
                    .frame(width: side, height: side)
                    .offset(x: metrics.spacing.lg - metrics.spacing.sm)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { widgets.activate(kind) }
        .accessibilityElement(children: .combine)
        .help(help ?? status.title + " · " + status.detail)
    }
}
