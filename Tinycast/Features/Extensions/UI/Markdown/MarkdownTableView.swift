import SwiftUI

struct MarkdownTableView: View {

    @Environment(\.metrics) private var metrics
    let table: MarkdownBlock.Table
    let bundle: ExtensionBundle?

    var body: some View {
        Grid(
            alignment: .leadingFirstTextBaseline, horizontalSpacing: metrics.spacing.xl,
            verticalSpacing: metrics.spacing.sm
        ) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { column, cell in
                    MarkdownText(source: cell, bundle: bundle)
                        .font(metrics.typography.sectionHeader)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .gridColumnAlignment(alignment(at: column))
                }
            }
            GridRow {
                Rectangle()
                    .fill(Theme.Colors.cardStroke)
                    .frame(height: Theme.Size.hairline)
                    .gridCellUnsizedAxes(.horizontal)
                    .gridCellColumns(table.header.count)
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        MarkdownText(source: cell, bundle: bundle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        // Given only a width, Grid measures a wrapping row a line short of what it draws.
        .fixedSize(horizontal: false, vertical: true)
        .padding(metrics.spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .stroke(Theme.Colors.cardStroke))
    }

    private func alignment(at column: Int) -> HorizontalAlignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}
