import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Emoji")
    struct EmojiTests {
        @Test(arguments: Launch.palettes)
        func pinningFromSearchRestoresTheTonedGlyphWithoutPasting(_ layout: Launch) async throws {
            let preferences = ["emojiEnabled": "YES", "emojiSkinTone": "medium"]
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                try desktop.launch("Search Emoji & Symbols")
                let query = desktop.search("emoji")
                try query.requireText("")
                desktop.app.typeText("thumbs up")
                try query.requireText("thumbs up")
                let thumb = desktop.app.staticTexts["👍🏽"].firstMatch
                try thumb.requireVisible()
                try desktop.action("Pin Emoji")
                let file = desktop.support.appending(path: "emoji-pinned.json")
                #expect(try JSONDecoder().decode([String].self, from: Data(contentsOf: file)) == ["👍"])
                try desktop.relaunch()
                try desktop.launch("Search Emoji & Symbols")
                try query.requireText("")
                try desktop.app.staticTexts["Pinned"].requireVisible()
                try thumb.requireVisible()
                try desktop.action("Unpin Emoji")
                try desktop.app.staticTexts["Pinned"].requireGone()
            }
        }
    }
}
