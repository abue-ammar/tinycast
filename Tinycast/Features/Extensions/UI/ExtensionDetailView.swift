import SwiftUI

struct ExtensionDetailView: View {
    @Environment(\.metrics) private var metrics
    let detail: ExtensionUI.Detail
    var restoredOffset: CGFloat?
    var noteScroll: ((CGFloat) -> Void)?

    @ViewBuilder
    var body: some View {
        if let noteScroll {
            content.modifier(ExtensionScrollOffset(restore: restoredOffset, noteOffset: noteScroll))
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                if let metadata = detail.metadata {
                    ForEach(metadata.indices, id: \.self) { index in
                        let field = metadata[index]
                        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                            Text(field.label)
                                .font(metrics.typography.rowTrailing)
                                .foregroundStyle(.secondary)
                            Text(field.value)
                                .font(metrics.typography.rowTitle)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "\(field.label), \(field.value)"))
                    }
                }
                if !detail.markdown.isEmpty {
                    MarkdownView(blocks: MarkdownBlock.parse(detail.markdown))
                        .font(metrics.typography.rowTitle)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, metrics.spacing.xxl)
            .padding(.top, metrics.spacing.md)
            .padding(.bottom, metrics.spacing.xxl)
            .hideNativeScrollers()
        }
        .edgeDissolve()
        .thinScrollbar()
        // The same limit as an extension's own `open` call.
        .environment(
            \.openURL,
            OpenURLAction { $0.scheme?.lowercased() == "https" ? .systemAction : .discarded })
    }
}
