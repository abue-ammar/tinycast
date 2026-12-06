import SwiftUI

/// An extension's image, fitted into a square: an SF Symbol as `symbol` draws it, or its own picture.
struct ExtensionImageView: View {
    enum SymbolStyle {
        /// Among a list's rows, where every symbol is the icon pack's tile.
        case tile
        case glyph
        case control
    }

    let image: ExtensionUI.Image
    let bundle: ExtensionBundle?
    let side: CGFloat
    let symbolStyle: SymbolStyle
    var loadImage: ((String) async -> String?)?
    var tracksScrollVisibility = true

    var body: some View {
        content
            .frame(width: side, height: side)
            .clipShape(clip)
    }

    @ViewBuilder
    private var content: some View {
        switch image.source {
        case .symbol(let name):
            switch symbolStyle {
            case .tile:
                IconTile(
                    symbol: name, tint: SettingsTab.extensions.tint, extent: IconCache.appIconBody)
            case .glyph:
                SymbolImage(name: name, size: side).foregroundStyle(tint ?? Theme.Colors.textPrimary)
            case .control:
                SymbolImage(name: name, size: side, monochrome: true, fitsBounds: true)
                    .foregroundStyle(tint ?? Theme.Colors.textSecondary)
            }
        case .asset(let path):
            if let bundle {
                ExtensionPicture(url: bundle.assetsURL.appending(path: path), side: side, tint: tint)
            }
        case .dataFile(let path):
            if let bundle {
                dataPicture(.file(path), in: bundle)
            }
        case .deferred(let key):
            if let bundle, loadImage != nil {
                dataPicture(.deferred(key), in: bundle)
            }
        case .fileIcon(let path):
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit()
        }
    }

    private func dataPicture(_ source: ExtensionDataPicture.Source, in bundle: ExtensionBundle) -> some View {
        ExtensionDataPicture(
            source: source, root: bundle.dataFolder, revision: image.revision,
            side: side, tint: tint, loadImage: loadImage, tracksScrollVisibility: tracksScrollVisibility)
    }

    private var tint: Color? {
        image.tint.flatMap(\.nsColor).map(Color.init(nsColor:))
    }

    private var clip: AnyShape {
        switch image.mask {
        case .circle: AnyShape(Circle())
        case .roundedRectangle: AnyShape(RoundedRectangle(cornerRadius: side / 5, style: .continuous))
        case nil: AnyShape(Rectangle())
        }
    }
}

private struct ExtensionDataPicture: View {
    enum Source: Equatable {
        case file(String)
        case deferred(String)
    }

    private struct Request: Equatable {
        let source: Source
        let root: URL
        let revision: Int?
        let maxPixel: Int
    }

    @Environment(\.displayScale) private var displayScale
    let source: Source
    let root: URL
    let revision: Int?
    let side: CGFloat
    let tint: Color?
    let loadImage: ((String) async -> String?)?
    let tracksScrollVisibility: Bool
    @State private var isVisible = false
    @State private var result: (request: Request, image: CGImage)?

    var body: some View {
        let request = Request(
            source: source, root: root, revision: revision,
            maxPixel: Int((side * displayScale).rounded(.up)))
        let visibleRequest = isVisible || !tracksScrollVisibility ? request : nil
        Group {
            if let visibleRequest, let result, result.request == visibleRequest {
                Image(decorative: result.image, scale: displayScale)
                    .renderingMode(tint == nil ? .original : .template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(tint ?? .primary)
            } else {
                Color.clear
            }
        }
        .onScrollVisibilityChange(threshold: 0.1) { visible in isVisible = visible }
        .onDisappear {
            isVisible = false
            result = nil
        }
        .task(id: visibleRequest) {
            guard !Task.isCancelled else { return }
            result = nil
            guard let request = visibleRequest else { return }
            let path =
                switch request.source {
                case .file(let path): path
                case .deferred(let key): await loadImage?(key)
                }
            guard let path, !Task.isCancelled,
                let image = await ExtensionDataImage.thumbnail(
                    path, in: request.root, maxPixel: request.maxPixel),
                !Task.isCancelled
            else { return }
            result = (request, image)
        }
    }
}

private struct ExtensionPicture: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let side: CGFloat
    let tint: Color?
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image, let tint {
                Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().foregroundStyle(tint)
            } else if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            let maxPixel = side * displayScale
            image = ImageThumbnail.cached(url, maxPixel: maxPixel)
            if image == nil { image = await ImageThumbnail.loadAsync(url, maxPixel: maxPixel) }
        }
    }
}
