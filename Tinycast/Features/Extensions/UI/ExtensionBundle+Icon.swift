import AppKit

extension ExtensionBundle {
    /// Resolve the launcher icon without starting the extension. A personal glyph applies to all commands.
    @MainActor func icon(
        for command: ExtensionManifest.Command? = nil, record: ExtensionRecord = ExtensionRecord()
    ) -> TileArtwork {
        let specific = command?.icon
        let commandGlyph = specific.flatMap(glyph)
        let declared = commandGlyph == nil ? nil : specific?.tint
        let tint = (declared ?? manifest.icon.tint).flatMap { IconTint(rawValue: $0.rawValue) }
        let glyph = record.iconGlyph ?? commandGlyph ?? glyph(manifest.icon)
        return TileArtwork(
            glyph: glyph ?? .symbol(SettingsTab.extensions.systemImage),
            tint: record.iconTint ?? tint ?? SettingsTab.extensions.tint)
    }

    @MainActor private func glyph(_ icon: ExtensionManifest.Icon) -> TileArtwork.Glyph? {
        if let symbol = icon.symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return .symbol(symbol)
        }
        if let path = icon.svg, let data = iconAssets[path] { return .svg(data) }
        return nil
    }
}
