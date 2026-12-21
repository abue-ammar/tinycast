import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Launcher")
    struct LauncherTests {
        private let favorites = [
            "quicklinksEnabled": "YES",
            "favoriteApps": #"("command:calculator-history","command:search-quicklinks")"#
        ]

        private func widgetPreferences(_ slots: String, compact: Bool = false) -> [String: String] {
            let widget = """
                {"slots":[\(slots)],"hidden":false,"hideTitles":false,"zones":["UTC"]}
                """
            var preferences = favorites
            let bytes = widget.utf8.map { String(format: "%02x", $0) }.joined()
            preferences["widgetLayout"] = "<\(bytes)>"
            if compact {
                preferences["showWidgetsInCompactMode"] = "YES"
                preferences["compactBarCommands"] = #"("command:search-quicklinks")"#
            }
            return preferences
        }

        @Test func compactWidgetsKeepSearchAnchoredThroughActionsAndResults() async throws {
            let slots = #"{"kind":"weather","span":6},{"kind":"flightTracker","span":6}"#
            let preferences = widgetPreferences(slots, compact: true)
            try await EndToEnd.run(.compact, preferences: preferences) { desktop in
                let search = desktop.search()
                let weather = desktop.app.descendants(matching: .any)["Weather"]
                let menu = desktop.app.buttons["palette.menu"]
                let history = desktop.app.staticTexts["Calculator History"]
                try weather.requireVisible()
                try desktop.app.buttons["Search Quicklinks"].requireGone()
                try history.requireGone()
                let y = search.frame.midY
                let viewport = desktop.app.scrollViews.firstMatch
                try viewport.requireVisible()
                #expect(viewport.frame.contains(search.frame))
                #expect(abs(viewport.frame.maxY - weather.frame.maxY - 8) <= 1)
                try #require(weather.frame.minY > search.frame.maxY)
                desktop.key(.upArrow)
                desktop.command("k")
                try desktop.button(startingWith: "Choose City").requireVisible()
                desktop.key(.escape)
                desktop.key(.rightArrow)
                desktop.command("k")
                try desktop.button(startingWith: "Add a Flight").requireVisible()
                desktop.key(.escape)
                try menu.requireGone()
                desktop.key(.downArrow)
                try history.requireVisible()
                try menu.requireVisible()
                #expect(abs(search.frame.midY - y) <= 1)
                desktop.key(.escape)
                try history.requireGone()
                try weather.requireVisible()
                desktop.app.typeText("2+2")
                try search.requireText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                try weather.requireGone()
                #expect(abs(search.frame.midY - y) <= 1)
                desktop.key(.escape)
                try search.requireText("")
                try weather.requireVisible()
                try menu.requireGone()
                #expect(viewport.frame.contains(search.frame))
            }
        }

        @Test func removingTheLastCompactWidgetRestoresTheSavedShortcuts() async throws {
            let slots = #"{"kind":"weather","span":12}"#
            let preferences = widgetPreferences(slots, compact: true)
            try await EndToEnd.run(.compact, preferences: preferences) { desktop in
                let weather = desktop.app.descendants(matching: .any)["Weather"]
                try weather.requireVisible()
                weather.rightClick()
                try desktop.button(startingWith: "Remove Widget").clickWhenReady()
                try weather.requireGone()
                try desktop.app.buttons["Search Quicklinks"].requireVisible()
                desktop.key(.rightArrow)
                desktop.key(.return)
                try desktop.search("quicklinks").requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func rightClickTargetsTheClickedRowInsteadOfTheFirstFavorite(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: favorites) { desktop in
                if layout == .compact { desktop.key(.downArrow) }
                let history = desktop.app.staticTexts["Calculator History"]
                let links = desktop.app.staticTexts["Search Quicklinks"]
                try history.requireVisible()
                try links.requireVisible()
                try #require(history.frame.midY < links.frame.midY)
                links.rightClick()
                try desktop.app.textFields["Search for actions…"].requireText("")
                try desktop.button(startingWith: "Hide from Search").clickWhenReady()
                try links.requireGone()
                try history.clickWhenReady()
                try desktop.search("calculatorHistory").requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func reorderingUnderAWidgetPreservesSelectionAndNumberedShortcuts(_ layout: Launch) async throws {
            let preferences = widgetPreferences(#"{"kind":"worldClocks","span":12}"#)
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                desktop.key(.upArrow)
                let clock = desktop.button(startingWith: "Copy Time")
                try clock.requireVisible()
                desktop.key(.downArrow)
                try clock.requireGone()
                let history = desktop.app.staticTexts["Calculator History"]
                let links = desktop.app.staticTexts["Search Quicklinks"]
                try history.requireVisible()
                try links.requireVisible()
                try #require(history.frame.midY < links.frame.midY)
                desktop.key(.downArrow, [.command, .option])
                try #require(links.frame.midY < history.frame.midY)
                desktop.key(.return)
                try desktop.search("calculatorHistory").requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("")
                desktop.command("1")
                try desktop.search("quicklinks").requireText("")
                desktop.key(.escape)
                try desktop.search().requireText("")
                desktop.command("2")
                try desktop.search("calculatorHistory").requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func downFromTheCalculatorCardRunsTheFirstFallback(_ layout: Launch) async throws {
            let preferences = ["aiEnabled": "NO", "disabledFallbacks": #"("command:run-shell-command")"#]
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                desktop.app.typeText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                try desktop.app.staticTexts["Define Word"].firstMatch.requireVisible()
                let define = desktop.button(startingWith: "Define Word")
                let copy = desktop.button(startingWith: "Copy Answer")
                try copy.requireVisible()
                desktop.key(.downArrow)
                // Verify the footer before Return could copy the calculator result.
                try define.requireVisible()
                try copy.requireGone()
                for back in [XCUIKeyboardKey.escape, .delete] {
                    desktop.key(.return)
                    try desktop.search("dictionary").requireText("2+2")
                    desktop.key(.escape)
                    try desktop.search("dictionary").requireText("")
                    desktop.key(back)
                    try desktop.search().requireText("2+2")
                    try define.requireVisible()
                    try copy.requireGone()
                }
            }
        }

        @Test(arguments: Launch.palettes)
        func favoritesAndHiddenCommandsSurviveRelaunch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let name = "Calculator History"
                try desktop.find(name)
                try desktop.action("Add to Favorites")
                try checkFavorite(desktop)
                try desktop.relaunch()
                try desktop.find(name)
                try checkFavorite(desktop)
                try desktop.action("Hide from Search")
                try desktop.app.staticTexts[name].requireGone()
                try desktop.relaunch()
                desktop.app.typeText(name)
                try desktop.search().requireText(name)
                try desktop.app.staticTexts["Run Shell Command"].firstMatch.requireVisible()
                try desktop.app.staticTexts[name].requireGone()
                desktop.key(.escape)
                try desktop.find("Define Word")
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
