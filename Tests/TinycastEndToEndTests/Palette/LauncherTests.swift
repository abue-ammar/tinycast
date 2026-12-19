import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Launcher")
    struct LauncherTests {
        @Test(arguments: Launch.palettes)
        func downFromTheCalculatorCardRunsTheFirstFallback(_ layout: Launch) async throws {
            let preferences = ["aiEnabled": "NO", "disabledFallbacks": #"("command:run-shell-command")"#]
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                desktop.app.typeText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                try desktop.app.staticTexts["Define Word"].firstMatch.requireVisible()
                desktop.key(.downArrow)
                // Verify the footer before Return could copy the calculator result.
                try desktop.button(startingWith: "Define Word").requireVisible()
                desktop.key(.return)
                try desktop.search("dictionary").requireText("2+2")
                desktop.key(.escape)
                try desktop.search("dictionary").requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("2+2")
            }
        }

        @Test(arguments: Launch.palettes)
        func favoritesAndHiddenCommandsSurviveRelaunch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let name = "Calculator History"
                try desktop.find(name)
                try desktop.action("Add to Favorites")
                try checkFavorite(desktop)
                try desktop.relaunch(readingSaved: ["favoriteApps"])
                try desktop.find(name)
                try checkFavorite(desktop)
                try desktop.action("Hide from Search")
                try desktop.app.staticTexts[name].requireGone()
                try desktop.relaunch(readingSaved: ["hiddenLauncherItems"])
                desktop.app.typeText(name)
                try desktop.search().requireText(name)
                try desktop.app.staticTexts["Run Shell Command"].firstMatch.requireVisible()
                try desktop.app.staticTexts[name].requireGone()
            }
        }

        private func checkFavorite(_ desktop: Desktop) throws {
            desktop.command("k")
            try desktop.button(startingWith: "Remove from Favorites").requireVisible()
            desktop.key(.escape)
            try desktop.app.textFields["Search for actions…"].requireGone()
        }

        @Test(arguments: Launch.palettes)
        func tabFromAnUnsentDraftSkipsDisabledClipboardAndRestoresRootSearch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["aiEnabled": "YES"]) { desktop in
                // An empty launcher query opens Quick AI without submitting anything.
                desktop.key(.tab)
                try desktop.search("ai").requireText("")
                desktop.app.typeText("Unsent draft")
                try desktop.search("ai").requireText("Unsent draft")
                desktop.key(.tab)
                try desktop.search().requireText("Unsent draft")
                try desktop.search("clipboard").requireGone()
                desktop.key(.escape)
                try desktop.search().requireText("")
                desktop.key(.escape)
                try desktop.search().requireGone()
                try desktop.search("ai").requireGone()
            }
        }
    }
}
