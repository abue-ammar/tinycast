import SwiftUI

struct MarkdownText: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.markdownReferences) private var references
    let source: String
    let bundle: ExtensionBundle?

    var body: some View {
        let parts = MarkdownInline.parts(source, metrics, references: references)
        if case .text(let text) = parts.first, parts.count == 1 {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } else {
            let rows = MarkdownInline.rows(parts)
            VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                ForEach(rows.indices, id: \.self) { index in
                    switch rows[index] {
                    case .picture(let image):
                        ExtensionMarkdownImage(image: image, bundle: bundle)
                    case .line(let parts):
                        MarkdownLineText(parts: parts, bundle: bundle)
                    }
                }
            }
        }
    }
}

private struct MarkdownLineText: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.displayScale) private var displayScale
    @Environment(\.extensionMediaVisible) private var surfaceVisible
    @Environment(\.extensionRemoteImages) private var remoteImages
    let parts: [MarkdownInline.Part]
    let bundle: ExtensionBundle?
    @State private var visible = false
    @State private var loaded: (request: Request, images: [MarkdownImage: Image])?

    private struct Request: Equatable {
        let images: [MarkdownImage]
        let bundle: ExtensionBundle
        let scale: CGFloat
        let displayScale: CGFloat
    }

    var body: some View {
        let images = parts.compactMap { part -> MarkdownImage? in
            if case .image(let image) = part { return image }
            return nil
        }
        if let bundle, !images.isEmpty {
            let request =
                visible && surfaceVisible
                ? Request(images: images, bundle: bundle, scale: metrics.scale, displayScale: displayScale)
                : nil
            let badges =
                if let loaded, loaded.request == request { loaded.images } else { [MarkdownImage: Image]() }
            MarkdownInline.typeset(parts, metrics, images: badges)
                .fixedSize(horizontal: false, vertical: true)
                .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
                .onDisappear {
                    visible = false
                    loaded = nil
                }
                .task(id: request) { await load(request) }
        } else {
            MarkdownInline.typeset(parts, metrics).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load(_ request: Request?) async {
        guard !Task.isCancelled else { return }
        loaded = nil
        guard let request else { return }
        loaded = (request, [:])
        var seen: Set<MarkdownImage> = []
        for image in request.images where seen.insert(image).inserted {
            let picture = await badge(image, in: request.bundle)
            guard !Task.isCancelled, loaded?.request == request else { return }
            loaded?.images[image] = picture
        }
    }

    private func badge(_ image: MarkdownImage, in bundle: ExtensionBundle) async -> Image? {
        guard let source = image.source(in: bundle), let size = image.inlineSize else { return nil }
        let pixel = Int((max(size.width, size.height) * metrics.scale * displayScale).rounded(.up))
        guard let frame = await source.load(remoteImages: remoteImages, maxPixel: pixel)?.first,
            !Task.isCancelled
        else { return nil }
        let scale = max(CGFloat(frame.image.width) / size.width, CGFloat(frame.image.height) / size.height)
        return Image(frame.image, scale: scale / metrics.scale, label: Text(verbatim: image.altText ?? ""))
    }
}
