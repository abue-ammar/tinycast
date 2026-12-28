import Foundation

/// The visible glyph and the tint for the standard icon style.
struct TileArtwork: Hashable, Sendable {
    enum Glyph: Hashable, Sendable, Codable {
        case symbol(String)
        case svg(Data)
    }

    var glyph: Glyph
    var tint: IconTint

    init(glyph: Glyph, tint: IconTint) {
        self.glyph = glyph
        self.tint = tint
    }

    init(symbol: String, tint: IconTint) {
        self.init(glyph: .symbol(symbol), tint: tint)
    }
}
