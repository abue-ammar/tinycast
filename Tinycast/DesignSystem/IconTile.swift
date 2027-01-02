import SwiftUI

struct IconTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let icon: TileArtwork
    private let style: IconStyleSignal
    /// The share of the frame the tile paints, so it can sit among app icons' built-in margin.
    let extent: CGFloat

    init(_ icon: TileArtwork, extent: CGFloat = 1, style: IconStyleSignal = IconCache.style) {
        self.icon = icon
        self.extent = extent
        self.style = style
    }

    init(symbol: String, tint: IconTint, extent: CGFloat = 1) {
        self.init(TileArtwork(symbol: symbol, tint: tint), extent: extent)
    }

    var body: some View {
        let paint = IconTilePaint(icon.tint, style.tileTheme, onDarkSurface: colorScheme == .dark)
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * extent
            glyph
                .modifier(IconTileFace(paint: paint, side: side))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    @ViewBuilder private var glyph: some View {
        switch icon.glyph {
        case .symbol(let name):
            if NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil {
                Image(name).renderingMode(.template).resizable()
            } else {
                Image(systemName: name).resizable()
            }
        case .mask(let data):
            TemplateGlyph(data: data)
        }
    }

    private struct TemplateGlyph: View {
        let data: Data
        @State private var loaded: (data: Data, image: CGImage?)?

        var body: some View {
            if let mask = IconCache.cachedMask(data) ?? (loaded?.data == data ? loaded?.image : nil) {
                Image(decorative: mask, scale: 1).renderingMode(.template).resizable()
            } else {
                Image(systemName: "puzzlepiece.extension.fill").resizable()
                    .task(id: data) {
                        let image = await IconCache.loadMask(data)
                        guard !Task.isCancelled else { return }
                        loaded = (data, image)
                    }
            }
        }
    }
}

private extension IconTilePaint {
    init(_ tint: IconTint, _ theme: SystemIconTheme, onDarkSurface: Bool) {
        let tile = Theme.IconTile.self
        let dark = theme.isDark(onDarkSurface: onDarkSurface)
        switch theme.material {
        case .regular:
            self.init(tint, dark: dark)
        case .clear:
            self.init(
                ground: dark ? tile.clearDarkGround : tile.clearLightGround,
                ink: dark ? tile.clearDarkInk : tile.clearLightInk, dark: dark)
        case .tinted:
            let shade = tile.tinted(theme.tint, isDark: dark)
            self.init(ground: dark ? Self.darkGround : shade, ink: dark ? shade : Self.whiteInk, dark: dark)
        }
    }
}
