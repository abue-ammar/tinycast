import SwiftUI

struct ExtensionDetailView: View {
    @Environment(\.metrics) private var metrics
    let detail: ExtensionUI.Detail
    let bundle: ExtensionBundle?
    let loadImage: (String) async -> String?
    let openQuickLook: (() -> Void)?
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
                if let openQuickLook {
                    BarButton(action: openQuickLook) {
                        Text("Quick Look").font(metrics.typography.bar)
                    }
                }
                if let metadata = detail.metadata {
                    ForEach(metadata.indices, id: \.self) { index in
                        ExtensionDetailMetadata(field: metadata[index], bundle: bundle, loadImage: loadImage)
                    }
                }
                if !detail.markdown.isEmpty {
                    MarkdownView(blocks: MarkdownBlock.parse(detail.markdown), bundle: bundle)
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

private struct ExtensionDetailMetadata: View {
    @Environment(\.metrics) private var metrics
    let field: ExtensionUI.Detail.Metadata
    let bundle: ExtensionBundle?
    let loadImage: (String) async -> String?

    var body: some View {
        switch field {
        case .text(let label, let value, let icon):
            let spoken = [label, value, icon?.altText].compactMap { $0 }.joined(separator: ", ")
            labeled(label) {
                HStack(spacing: metrics.spacing.sm) {
                    if let icon {
                        ExtensionImageView(
                            image: icon, bundle: bundle,
                            side: metrics.scaled(Theme.Typography.menuSymbolSize),
                            symbolStyle: .glyph, loadImage: loadImage)
                    }
                    Text(verbatim: value)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken))
            .accessibilityAddTraits(.isStaticText)
        case .tags(let label, let values):
            let spoken = ([label] + values.map(\.title)).joined(separator: ", ")
            labeled(label) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: metrics.spacing.xs) {
                        tags(values)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                        tags(values)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken))
            .accessibilityAddTraits(.isStaticText)
        case .link(let label, let title, let url):
            labeled(label) {
                if url.scheme?.lowercased() == "https" {
                    Link(destination: url) { Text(verbatim: title) }
                        .accessibilityLabel(Text(verbatim: "\(label), \(title)"))
                } else {
                    Text(verbatim: title)
                }
            }
        case .separator:
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
                .accessibilityHidden(true)
        }
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            Text(verbatim: label)
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
            content().font(metrics.typography.rowTitle)
        }
    }

    private func tags(_ values: [ExtensionUI.Detail.Metadata.Tag]) -> some View {
        ForEach(values.indices, id: \.self) { index in
            let tag = values[index]
            ExtensionTag(title: tag.title, color: tag.color)
        }
    }
}
