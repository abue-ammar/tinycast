import SwiftUI

/// Renders parsed markdown; the body is erased so a nested list cannot make `Body` circular.
struct MarkdownView: View {
    @Environment(\.metrics) private var metrics
    let blocks: [MarkdownBlock]
    let bundle: ExtensionBundle?
    var spacing: CGFloat?

    var body: AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: spacing ?? metrics.spacing.lg) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { offset, block in
                    MarkdownBlockView(block: block, bundle: bundle)
                        .padding(.top, offset > 0 && block.isHeading ? metrics.spacing.sm : 0)
                }
            })
    }
}

extension MarkdownBlock {
    /// A heading opens a section, so it takes more air above it than two paragraphs need.
    fileprivate var isHeading: Bool {
        if case .heading = self { return true }
        return false
    }
}

private struct MarkdownBlockView: View {
    @Environment(\.metrics) private var metrics
    let block: MarkdownBlock
    let bundle: ExtensionBundle?

    var body: some View {
        switch block {
        case .heading(let level, let text):
            MarkdownText(source: text, bundle: bundle)
                .font(MarkdownInline.headingFont(level, metrics))
        case .paragraph(let text):
            MarkdownText(source: text, bundle: bundle)
        case .bulletList(let items):
            MarkdownListView(items: items, start: nil, bundle: bundle)
        case .numberedList(let start, let items):
            MarkdownListView(items: items, start: start, bundle: bundle)
        case .code(let language, let text):
            MarkdownCodeView(language: language, text: text)
        case .quote(let blocks):
            MarkdownQuoteView(blocks: blocks, bundle: bundle)
        case .table(let table):
            MarkdownTableView(table: table)
        case .math(let formula):
            Text(formula.source)
        case .pendingMath:
            EmptyView()
        case .rule:
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
        }
    }
}

private struct MarkdownText: View {
    @Environment(\.metrics) private var metrics
    let source: String
    let bundle: ExtensionBundle?

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            ForEach(Array(MarkdownInline.parts(source, metrics).enumerated()), id: \.offset) { _, part in
                switch part {
                case .text(let text):
                    Text(text).fixedSize(horizontal: false, vertical: true)
                case .image(let url, let altText):
                    ExtensionMarkdownImage(url: url, altText: altText, bundle: bundle)
                }
            }
        }
    }
}

private struct MarkdownListView: View {

    @Environment(\.metrics) private var metrics
    let items: [MarkdownBlock.Item]
    /// Nil for a bulleted list; otherwise the number the first item counts from.
    let start: Int?
    let bundle: ExtensionBundle?

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.sm) {
                    marker(at: offset, checked: item.checked)
                        .frame(minWidth: metrics.size.markdownListMarker, alignment: .trailing)
                    MarkdownView(blocks: item.blocks, bundle: bundle, spacing: metrics.spacing.xs)
                }
            }
        }
    }

    @ViewBuilder private func marker(at offset: Int, checked: Bool?) -> some View {
        if let checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .foregroundStyle(checked ? Theme.Colors.success : Theme.Colors.textTertiary)
        } else if start != nil {
            // Padding to the list's widest number keeps a marker from wrapping mid-number.
            Text(orderedMarker(at: offset))
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Text(verbatim: "•").foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Right-aligned within the list by padding, since monospaced digits all measure the same.
    private func orderedMarker(at offset: Int) -> String {
        guard let start else { return "" }
        let widest = String(start + max(items.count - 1, 0)).count
        let number = String(start + offset)
        return String(repeating: " ", count: max(0, widest - number.count)) + number + "."
    }
}

private struct MarkdownQuoteView: View {

    @Environment(\.metrics) private var metrics
    let blocks: [MarkdownBlock]
    let bundle: ExtensionBundle?

    var body: some View {
        HStack(alignment: .top, spacing: metrics.spacing.lg) {
            RoundedRectangle(cornerRadius: metrics.radius.keyCap, style: .continuous)
                .fill(Theme.Colors.border)
                .frame(width: metrics.size.markdownQuoteBar)
            MarkdownView(blocks: blocks, bundle: bundle)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
