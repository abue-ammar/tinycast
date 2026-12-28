import SwiftUI

struct IconTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let icon: TileArtwork
    let preview: SystemIconTheme?
    /// The share of the frame the tile paints, so it can sit among app icons' built-in margin.
    let extent: CGFloat

    init(_ icon: TileArtwork, extent: CGFloat = 1, preview: SystemIconTheme? = nil) {
        self.icon = icon
        self.extent = extent
        self.preview = preview
    }

    init(symbol: String, tint: IconTint, extent: CGFloat = 1) {
        self.init(TileArtwork(symbol: symbol, tint: tint), extent: extent)
    }

    var body: some View {
        let paint = Paint(
            icon.tint, preview ?? IconCache.style.tileTheme, onDarkSurface: colorScheme == .dark)
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * extent
            let shape = RoundedRectangle(
                cornerRadius: side * IconCache.appIconCornerRatio, style: .continuous)
            glyph
                .scaledToFit()
                .fontWeight(.semibold)
                .fontDesign(.rounded)
                .foregroundStyle(paint.ink)
                .frame(width: side * Theme.IconTile.glyphRatio, height: side * Theme.IconTile.glyphRatio)
                .frame(width: side, height: side)
                .background(paint.ground, in: shape)
                .overlay {
                    shape.strokeBorder(
                        Theme.IconTile.edgeLight, lineWidth: side * Theme.IconTile.edgeLightRatio)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Pin the symbol variant independently of the tile's paint.
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder private var glyph: some View {
        switch icon.glyph {
        case .symbol(let name):
            if NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil {
                Image(name).renderingMode(.template).resizable()
            } else {
                Image(systemName: name).resizable()
            }
        case .svg(let data):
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

    private struct Paint {
        let ground: LinearGradient
        let ink: LinearGradient

        init(_ tint: IconTint, _ theme: SystemIconTheme, onDarkSurface: Bool) {
            let tile = Theme.IconTile.self
            switch (theme.material, theme.isDark(onDarkSurface: onDarkSurface)) {
            case (.regular, false): (ground, ink) = (tile.fill(tint), tile.whiteInk)
            case (.regular, true): (ground, ink) = (tile.darkGround, tile.darkInk(tint))
            case (.clear, false): (ground, ink) = (tile.clearLightGround, tile.clearLightInk)
            case (.clear, true): (ground, ink) = (tile.clearDarkGround, tile.clearDarkInk)
            case (.tinted, false): (ground, ink) = (tile.tinted(theme.tint, isDark: false), tile.whiteInk)
            case (.tinted, true): (ground, ink) = (tile.darkGround, tile.tinted(theme.tint, isDark: true))
            }
        }
    }
}
