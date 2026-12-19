import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Palette")
    struct PaletteTests {
        @Test(arguments: Launch.palettes)
        func clickingOutsideEmptyActionsConsumesOnlyTheFirstClick(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                try desktop.find("Calculator History")
                desktop.command("k")
                let filter = desktop.app.textFields["Search for actions…"]
                try filter.requireText("")
                desktop.app.typeText("zzzzzzzzzz")
                try desktop.app.staticTexts["No Results"].requireVisible()
                desktop.key(.return)
                try filter.requireText("zzzzzzzzzz")
                let menu = desktop.app.buttons["palette.menu"]
                let about = desktop.button(startingWith: "About Tinycast")
                try menu.clickWhenReady()
                try filter.requireGone()
                try about.requireGone()
                try desktop.search().requireText("Calculator History")
                try menu.clickWhenReady()
                try about.requireVisible()
                desktop.key(.escape)
                try about.requireGone()
                desktop.command("a")
                desktop.app.typeText("new search")
                try desktop.search().requireText("new search")
            }
        }

        @Test func compactShortcutsSkipDisabledCommandsAndGiveTypingBackToSearch() async throws {
            let preferences = [
                "emojiEnabled": "YES", "quicklinksEnabled": "YES",
                "compactBarCommands":
                    #"("command:search-emoji","command:search-files","command:search-quicklinks")"#
            ]
            try await EndToEnd.run(.compact, preferences: preferences) { desktop in
                let search = desktop.search()
                let emoji = desktop.app.buttons["Search Emoji & Symbols"]
                let links = desktop.app.buttons["Search Quicklinks"]
                try links.requireVisible()
                try desktop.app.buttons["Search Files"].requireGone()
                desktop.key(.rightArrow)
                try #require(emoji.isSelected)
                desktop.key(.rightArrow)
                try #require(links.isSelected)
                desktop.key(.rightArrow)
                try #require(links.isSelected)
                desktop.key(.downArrow)
                try desktop.search("quicklinks").requireText("")
                desktop.key(.escape)
                try links.requireVisible()
                let y = search.frame.midY
                desktop.key(.rightArrow)
                try #require(emoji.isSelected)
                desktop.app.typeText("2+2")
                try search.requireText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                #expect(abs(search.frame.midY - y) <= 1)
                desktop.key(.escape)
                try search.requireText("")
                try links.clickWhenReady()
                try desktop.search("quicklinks").requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeClearsSearchBeforeClosing(_ layout: Launch) async throws {
            try await checkRootEscape(layout, behavior: "navigateBackOrClose")
        }

        @Test(arguments: Launch.palettes)
        func escapeStillClearsSearchWhenCloseAndPopIsSelected(_ layout: Launch) async throws {
            try await checkRootEscape(layout, behavior: "closeAndPopToRoot")
        }

        private func checkRootEscape(_ layout: Launch, behavior: String) async throws {
            try await EndToEnd.run(layout, preferences: ["escapeKeyBehavior": behavior]) { desktop in
                let field = desktop.search()
                let menu = desktop.app.buttons["palette.menu"]
                desktop.app.typeText("2+2")
                try field.requireText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                try menu.requireVisible()
                desktop.key(.escape)
                try field.requireText("")
                if layout == .compact {
                    try menu.requireGone()
                    desktop.key(.downArrow)
                    try menu.requireVisible()
                    desktop.key(.escape)
                    try field.requireText("")
                    try menu.requireGone()
                } else {
                    try menu.requireVisible()
                }
                desktop.key(.escape)
                try field.requireGone()
                try await desktop.reopen()
                try field.requireText("")
                desktop.app.typeText("reset")
                try field.requireText("reset")
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeWalksBackThroughSearchAndRestoresTheSelectedCommand(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                try desktop.launch("Calculator History")
                let history = desktop.search("calculatorHistory")
                try history.requireText("")
                desktop.app.typeText("42")
                try history.requireText("42")
                desktop.key(.escape)
                try history.requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("Calculator History")
                desktop.key(.return)
                try history.requireText("")
                desktop.key(.delete)
                try desktop.search().requireText("Calculator History")
                desktop.key(.escape)
                try desktop.search().requireText("")
                desktop.key(.escape)
                try desktop.search().requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeUnwindsNestedCommandsWhileTabResetsTheStack(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["quicklinksEnabled": "YES"]) { desktop in
                try desktop.launch("Search Quicklinks")
                let browser = desktop.search("quicklinks")
                try browser.requireText("")
                desktop.app.typeText("Memo")
                try browser.requireText("Memo")
                try await desktop.openHistory()
                let history = desktop.search("calculatorHistory")
                try history.requireText("")
                desktop.key(.escape)
                try browser.requireText("Memo")
                desktop.key(.escape)
                try browser.requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("Search Quicklinks")

                desktop.key(.return)
                try browser.requireText("")
                try await desktop.openHistory()
                try history.requireText("")
                desktop.app.typeText("42")
                try history.requireText("42")
                desktop.key(.tab)
                try desktop.search().requireText("42")
                desktop.key(.escape)
                try desktop.search().requireText("")
                desktop.key(.escape)
                try desktop.search().requireGone()
                try browser.requireGone()
                try history.requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeClearsThenClosesActionsAndReturnsTypingToSearch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let field = desktop.search()
                try field.requireText("")
                desktop.app.typeText("Calculator History")
                try field.requireText("Calculator History")
                desktop.command("k")
                let menu = desktop.app.textFields["Search for actions…"]
                try menu.requireText("")
                desktop.app.typeText("pin")
                try menu.requireText("pin")
                desktop.key(.escape)
                try menu.requireText("")
                try field.requireText("Calculator History")
                desktop.key(.escape)
                try menu.requireGone()
                try field.requireText("Calculator History")
                desktop.command("a")
                desktop.app.typeText("new search")
                try field.requireText("new search")
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeCanCloseASubscreenAndOverrideDelayedReset(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout,
                preferences: [
                    "escapeKeyBehavior": "closeAndPopToRoot", "popToRootTimeout": "90"
                ]
            ) { desktop in
                try desktop.launch("Calculator History")
                let history = desktop.search("calculatorHistory")
                try history.requireText("")
                desktop.app.typeText("42")
                try history.requireText("42")
                desktop.key(.escape)
                try history.requireText("")
                desktop.key(.escape)
                try history.requireGone()
                try desktop.search().requireGone()
                try await desktop.reopen()
                try desktop.search().requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func closingPopsToAnEmptyRootImmediately(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                try closeHistory(desktop)
                try await desktop.reopen()
                try desktop.search().requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func reopeningDuringTheDelayRestoresTheScreenQueryAndBackStack(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["popToRootTimeout": "90"]) { desktop in
                try closeHistory(desktop)
                try await desktop.reopen()
                let history = desktop.search("calculatorHistory")
                try history.requireText("42")
                desktop.key(.escape)
                try history.requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("Calculator History")
            }
        }

        private func closeHistory(_ desktop: Desktop) throws {
            try desktop.launch("Calculator History")
            let history = desktop.search("calculatorHistory")
            try history.requireText("")
            desktop.app.typeText("42")
            try history.requireText("42")
            desktop.command("w")
            try history.requireGone()
        }

        @Test(arguments: Launch.palettes)
        func closingLongerThanTheDelayDropsTheQueryAndHistory(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["popToRootTimeout": "5"]) { desktop in
                try closeHistory(desktop)
                // The timer is only observable by reopening, which would cancel it before its deadline.
                try await Task.sleep(for: .seconds(6))
                try await desktop.reopen()
                try desktop.search().requireText("")
                desktop.key(.escape)
                try desktop.search().requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeAndBackspaceHaveDifferentDestinationsOnADirectlyOpenedScreen(_ layout: Launch) async throws
        {
            try await EndToEnd.run(layout) { desktop in
                let history = desktop.search("calculatorHistory")
                desktop.key(.escape)
                try desktop.search().requireGone()
                try await desktop.openHistory()
                try history.requireText("")
                desktop.key(.escape)
                try history.requireGone()
                try desktop.search().requireGone()
                try await desktop.openHistory()
                try history.requireText("")
                desktop.key(.delete)
                try desktop.search().requireText("")
            }
        }

        @Test(
            .enabled(
                if: EndToEnd.testCommandEscape, "Command-Escape needs Accessibility for Tinycast Dev E2E."),
            arguments: Launch.palettes)
        func commandEscapePopsToEmptySearchWithoutClosingThePalette(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                try desktop.launch("Calculator History")
                let history = desktop.search("calculatorHistory")
                try history.requireText("")
                desktop.app.typeText("42")
                try history.requireText("42")
                desktop.key(.escape, .command)
                try desktop.search().requireText("")
                desktop.app.typeText("reset")
                try desktop.search().requireText("reset")
            }
        }
    }
}
