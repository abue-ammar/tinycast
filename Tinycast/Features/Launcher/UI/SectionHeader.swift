import SwiftUI

struct SectionHeader: View {
    @Environment(\.metrics) private var metrics
    let title: String?
    var subtitle: String?
    /// The first header hugs the top; later ones get spacing above, reading as below.
    var isFirst = false
    var configure: (() -> Void)?
    var configureHelp = String(localized: "Configure…")

    var body: some View {
        HStack(spacing: metrics.spacing.sm) {
            if let title {
                Text(title)
                    .lineLimit(1)
                    .layoutPriority(subtitle == nil ? 0 : 1)
            }
            if let subtitle {
                Text(subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
            if let configure {
                Button(action: configure) {
                    Image(systemName: "gearshape")
                        .imageScale(.small)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(configureHelp)
            }
            Spacer(minLength: 0)
        }
        .font(metrics.typography.sectionHeader)
        .foregroundStyle(.secondary)
        .padding(.horizontal, metrics.spacing.md)
        .padding(.top, isFirst ? metrics.spacing.xs : metrics.spacing.sectionSpacing)
        .padding(.bottom, metrics.spacing.sectionHeaderBottom)
    }
}
