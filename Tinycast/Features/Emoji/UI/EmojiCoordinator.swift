import AppKit

/// Owns emoji delivery: frequency tallies the base glyph, the configured tone applies at copy time.
@MainActor
final class EmojiCoordinator {
    private let index: EmojiIndex
    private let frequentEmoji: FrequentEmojiStore
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator

    init(
        index: EmojiIndex, frequentEmoji: FrequentEmojiStore, settings: AppSettings,
        appIndex: AppIndex, palette: PaletteState, paletteCoordinator: PaletteCoordinator
    ) {
        self.index = index
        self.frequentEmoji = frequentEmoji
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
    }

    func applyEnabled() {
        appIndex.setCommandsVisible([.searchEmoji], settings.emojiEnabled)
        if settings.emojiEnabled {
            index.start(languages: SystemLanguages.preferred)
        } else {
            palette.removeScreen(.emoji)
            index.stop()
        }
    }

    func show(seeding query: String? = nil) {
        guard settings.emojiEnabled else { return }
        paletteCoordinator.togglePalette(mode: .emoji, seeding: query)
    }

    func pasteEmoji(_ entry: EmojiEntry) {
        frequentEmoji.record(entry.glyph)
        let target = paletteCoordinator.dismissForPaste()
        Paster.pasteString(entry.display(tone: settings.emojiSkinTone), into: target)
    }

    func copyEmoji(_ entry: EmojiEntry) {
        frequentEmoji.record(entry.glyph)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyString(entry.display(tone: settings.emojiSkinTone))
    }

    func pasteEmojiKeepingWindowOpen(_ entry: EmojiEntry) {
        frequentEmoji.record(entry.glyph)
        Paster.pasteString(
            entry.display(tone: settings.emojiSkinTone), into: paletteCoordinator.pasteTarget,
            delivery: .inPlace)
    }
}
