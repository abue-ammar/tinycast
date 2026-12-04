import SwiftUI

/// An extension's image, fitted into a square: an SF Symbol as `symbol` draws it, or its own picture.
struct ExtensionImageView: View {
    enum SymbolStyle {
        /// Among a list's rows, where every symbol is the icon pack's tile.
        case tile
        case glyph
    }

    let image: ExtensionUI.Image
    let assets: URL?
    let side: CGFloat
    let symbolStyle: SymbolStyle

    var body: some View {
        content.frame(width: side, height: side)
    }

    @ViewBuilder
    private var content: some View {
        switch image {
        case .symbol(let name):
            switch symbolStyle {
            case .tile:
                IconTile(
                    symbol: name, tint: SettingsTab.extensions.tint, extent: IconCache.appIconBody)
            case .glyph:
                SymbolImage(name: name, size: side).foregroundStyle(Theme.Colors.textPrimary)
            }
        case .asset(let path):
            if let assets { ExtensionAssetImage(url: assets.appending(path: path), side: side) }
        }
    }
}

private struct ExtensionAssetImage: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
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
