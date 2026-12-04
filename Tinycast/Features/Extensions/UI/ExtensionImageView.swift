import SwiftUI

/// An extension's image, fitted into a square: an SF Symbol as `symbol` draws it, or its own picture.
struct ExtensionImageView: View {
    enum SymbolStyle {
        /// Among a list's rows, where every symbol is the icon pack's tile.
        case tile
        case glyph
    }

    let image: ExtensionUI.Image
    let bundle: ExtensionBundle?
    let side: CGFloat
    let symbolStyle: SymbolStyle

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
            }
        case .asset(let path):
            if let bundle {
                ExtensionPicture(url: bundle.assetsURL.appending(path: path), side: side, tint: tint)
            }
        case .dataFile(let path):
            if let bundle {
                ExtensionPicture(url: bundle.dataFolder.appending(path: path), side: side, tint: tint)
            }
        case .fileIcon(let path):
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit()
        }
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
