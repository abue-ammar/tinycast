import AppKit

extension ExtensionBundle {
    /// An unavailable command icon falls back to the extension's glyph and tint together.
    @MainActor func icon(for command: ExtensionManifest.Command? = nil) -> TileArtwork {
        let commandGlyph = command?.icon.flatMap(glyph)
        let commandTint = commandGlyph == nil ? nil : command?.icon?.tint
        let tint = (commandTint ?? manifest.icon.tint).flatMap { IconTint(rawValue: $0.rawValue) }
        return TileArtwork(
            glyph: commandGlyph ?? glyph(manifest.icon) ?? .symbol(SettingsTab.extensions.systemImage),
            tint: tint ?? SettingsTab.extensions.tint)
    }

    @MainActor private func glyph(_ icon: ExtensionManifest.Icon) -> TileArtwork.Glyph? {
        if let symbol = icon.symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return .symbol(symbol)
        }
        if let path = icon.svg, let data = iconAssets[path] { return .svg(data) }
        return nil
    }
}
