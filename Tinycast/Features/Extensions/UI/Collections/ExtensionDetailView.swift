import SwiftUI

struct ExtensionDetailView: View {
    @Environment(\.metrics) private var metrics
    let detail: ExtensionUI.Detail
    let bundle: ExtensionBundle?
    let loadImage: (String) async -> String?
    let openQuickLook: (() -> Void)?
    var restoredOffset: CGFloat?
    var noteScroll: ((CGFloat) -> Void)?
    @State private var showsInformation = true

    var body: some View {
        GeometryReader { geometry in
            let placement = Placement(detail, width: geometry.size.width, metrics: metrics)
            HStack(spacing: 0) {
                document(placement)
                if placement == .sidebar {
                    Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
                        .accessibilityHidden(true)
                    pane { metadata }.frame(width: metrics.scaled(Theme.Size.extensionMetadataWidth))
                }
            }
        }
        // The same limit as an extension's own `open` call.
        .environment(
            \.openURL,
            OpenURLAction { $0.scheme?.lowercased() == "https" ? .systemAction : .discarded })
    }

    enum Placement {
        case single, sidebar, disclosure

        init(_ detail: ExtensionUI.Detail, width: CGFloat, metrics: InterfaceMetrics) {
            guard detail.metadata?.isEmpty == false, !detail.markdown.allSatisfy(\.isWhitespace) else {
                self = .single
                return
            }
            let remaining = width - metrics.scaled(Theme.Size.extensionMetadataWidth) - Theme.Size.hairline
            self = remaining >= metrics.size.extensionPreviewPaneMinimumWidth ? .sidebar : .disclosure
        }
    }

    @ViewBuilder
    private func document(_ placement: Placement) -> some View {
        let content = pane {
            if let openQuickLook {
                BarButton(action: openQuickLook) {
                    Text("Quick Look").font(metrics.typography.bar)
                }
            }
            if !detail.markdown.isEmpty {
                let document = MarkdownBlock.Document(detail.markdown)
                MarkdownView(blocks: document.blocks, bundle: bundle)
                    .environment(\.markdownReferences, document.references)
                    .font(metrics.typography.rowTitle)
            }
            switch placement {
            case .single: metadata
            case .disclosure:
                DisclosureGroup(isExpanded: $showsInformation) {
                    metadata.padding(.top, metrics.spacing.sm)
                } label: {
                    Text("Information").font(metrics.typography.sectionHeader)
                }
            case .sidebar: EmptyView()
            }
        }
        if let noteScroll {
            content.modifier(ExtensionScrollOffset(restore: restoredOffset, noteOffset: noteScroll))
        } else {
            content
        }
    }

    @ViewBuilder
    private var metadata: some View {
        if let fields = detail.metadata, !fields.isEmpty {
            VStack(alignment: .leading, spacing: metrics.spacing.md) {
                ForEach(fields.indices, id: \.self) { index in
                    ExtensionDetailMetadata(field: fields[index], bundle: bundle, loadImage: loadImage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pane(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.lg, content: content)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, metrics.spacing.xxl)
                .padding(.top, metrics.spacing.md)
                .padding(.bottom, metrics.spacing.xxl)
                .hideNativeScrollers()
        }
        .edgeDissolve()
        .thinScrollbar()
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
