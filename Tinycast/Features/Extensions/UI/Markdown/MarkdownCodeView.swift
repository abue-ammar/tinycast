import SwiftUI

/// Lines soft-wrap so the document keeps the scroll gesture.
struct MarkdownCodeView: View {
    @Environment(\.metrics) private var metrics
    let language: String?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            HStack(spacing: metrics.spacing.md) {
                if let language {
                    Text(language)
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                Spacer(minLength: 0)
                ChatCopyButton(text: text, label: String(localized: "Copy Code"))
            }
            if language?.lowercased() == "mermaid", let flow = MarkdownFlow(text) {
                ViewThatFits(in: .horizontal) {
                    if flow.horizontal { diagram(flow, horizontal: true).fixedSize() }
                    diagram(flow, horizontal: false)
                }
                .frame(maxWidth: .infinity)
            } else {
                Text(MarkdownSyntax.highlighted(text, language: language))
                    .font(metrics.typography.code)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .padding(.vertical, metrics.spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .stroke(Theme.Colors.cardStroke))
    }

    private func diagram(_ flow: MarkdownFlow, horizontal: Bool) -> some View {
        let layout =
            horizontal
            ? AnyLayout(HStackLayout(spacing: metrics.spacing.md))
            : AnyLayout(VStackLayout(spacing: metrics.spacing.sm))
        return layout {
            ForEach(flow.labels.indices, id: \.self) { index in
                if index > 0 {
                    Image(systemName: horizontal ? "arrow.right" : "arrow.down")
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityHidden(true)
                }
                Text(verbatim: flow.labels[index])
                    .font(metrics.typography.bar)
                    .padding(.horizontal, metrics.spacing.lg)
                    .padding(.vertical, metrics.spacing.sm)
                    .background(Theme.Colors.controlSurface, in: .rect(cornerRadius: metrics.radius.row))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
