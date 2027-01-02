import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Filter")
    struct PaletteFilterTests {
        struct Press: CustomTestStringConvertible, Sendable {
            let testDescription: String
            let mode: PaletteMode
            let expected: PaletteFilterAction

            var action: PaletteFilterAction {
                PaletteFilterAction.resolve(collapsed: false, mode: mode)
            }
        }

        @Test(arguments: [
            Press(
                testDescription: "the clipboard's type filter is what ⌘P has always opened",
                mode: .clipboard, expected: .clipboardFilter),
            Press(
                testDescription: "file search has a header filter of its own",
                mode: .fileSearch, expected: .fileSearchFilter),
            Press(
                testDescription: "the emoji picker exposes its category selector",
                mode: .emoji, expected: .emojiCategory),
            Press(
                testDescription: "the Store routes to its category filter",
                mode: .extensionStore, expected: .storeCategory),
            Press(
                testDescription: "the dictionary switches between dictionary and thesaurus",
                mode: .dictionary, expected: .dictionaryScope),
            Press(testDescription: "Quick AI opens its model selector", mode: .ai, expected: .aiModel)
        ])
        func aScreenWithAHeaderMenuOpensIt(_ press: Press) {
            #expect(press.action == press.expected)
        }

        /// Every other mode was untouched by ⌘P before and has to stay that way.
        @Test(arguments: [
            PaletteMode.launcher, .aiHistory, .calculatorHistory, .quicklinks, .snippets, .schedule,
            .uninstall, .extensionCommand, .storeDetails, .storePreview
        ])
        func aScreenWithoutAHeaderFilterLeavesCommandPWithTheField(_ mode: PaletteMode) {
            #expect(PaletteFilterAction.resolve(collapsed: false, mode: mode) == .ignored)
        }

        /// Collapsed there is no header to hang a button off, so no filter may open.
        @Test(arguments: [PaletteMode.clipboard, .fileSearch, .emoji, .ai, .extensionCommand, .launcher])
        func theCompactBarOpensNoFilter(_ mode: PaletteMode) {
            #expect(PaletteFilterAction.resolve(collapsed: true, mode: mode) == .ignored)
        }

        @Test func anExtensionFilterUsesTheHeaderShortcut() {
            #expect(
                PaletteFilterAction.resolve(
                    collapsed: false, mode: .extensionCommand, hasExtensionFilter: true)
                    == .extensionFilter)
            #expect(
                PaletteFilterAction.resolve(
                    collapsed: true, mode: .extensionCommand, hasExtensionFilter: true)
                    == .ignored)
        }
    }
}
