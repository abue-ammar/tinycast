import Foundation

/// The visible glyph and the tint for the standard icon style.
struct TileArtwork: Hashable, Sendable {
    enum Glyph: Hashable, Sendable {
        case symbol(String)
        case mask(Data)
    }

    let glyph: Glyph
    let tint: IconTint

    init(glyph: Glyph, tint: IconTint) {
        self.glyph = glyph
        self.tint = tint
    }

    init(symbol: String, tint: IconTint) {
        self.init(glyph: .symbol(symbol), tint: tint)
    }
}
