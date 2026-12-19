import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Deep Links")
    struct DeepLinkTests {
        @Test(arguments: Launch.palettes)
        func alwaysAllowSurvivesRelaunchOnlyForTheSameInput(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let first = try #require(URL(string: "tinycast-dev-e2e://search?fallbackText=Atlas1"))
                let second = try #require(URL(string: "tinycast-dev-e2e://search?fallbackText=Atlas2"))
                let allow = desktop.app.buttons["Always Allow"]
                try await desktop.reopen(url: first)
                try allow.clickWhenReady()
                try desktop.search().requireText("Atlas1")
                try desktop.relaunch()
                try await desktop.reopen(url: first)
                try desktop.search().requireText("Atlas1")
                try allow.requireGone()
                desktop.command("w")
                try desktop.search().requireGone()
                try await desktop.reopen(url: second)
                try allow.requireVisible()
                desktop.key(.escape)
                try allow.requireGone()
                try desktop.search().requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func anotherAskingLinkCannotReplaceOrQueueBehindConsent(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let first = try #require(URL(string: "tinycast-dev-e2e://search?fallbackText=Atlas1"))
                let second = try #require(URL(string: "tinycast-dev-e2e://search?fallbackText=Atlas2"))
                desktop.command("w")
                try desktop.search().requireGone()
                let allow = desktop.app.buttons["Run Once"]
                try await desktop.reopen(url: first)
                try allow.requireVisible()
                let message = desktop.app.staticTexts.matching(
                    NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "Atlas1", "Atlas1")
                ).firstMatch
                try message.requireVisible()
                try await desktop.reopen(url: second)
                try message.requireVisible()
                try allow.requireVisible()
                desktop.key(.return)
                try allow.requireGone()
                try message.requireGone()
                try desktop.search().requireGone()
                try await desktop.reopen(url: second)
                try allow.clickWhenReady()
                try desktop.search().requireText("Atlas2")
            }
        }

        @Test(arguments: Launch.palettes)
        func openingACommandAtLaunchThenOpeningItAgainTogglesTheScreen(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let url = try #require(URL(string: "tinycast-dev-e2e://command/calculator-history"))
                desktop.app.terminate()
                try #require(desktop.app.state == .notRunning)
                desktop.app.open(url)
                let history = desktop.search("calculatorHistory")
                try history.requireText("")
                try await desktop.openHistory()
                try history.requireGone()
                try desktop.search().requireGone()
                try await desktop.openHistory()
                try history.requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func outsideInputDefaultsToCancelAndRunOnceDoesNotGrantFutureAccess(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let url = try #require(
                    URL(string: "tinycast-dev-e2e://command/calculator-history?fallbackText=2%2B2"))
                let history = desktop.search("calculatorHistory")
                let allow = desktop.app.buttons["Run Once"]
                try await desktop.reopen(url: url)
                try allow.requireVisible()
                try history.requireGone()
                desktop.key(.return)
                try allow.requireGone()
                try history.requireGone()

                try await desktop.reopen(url: url)
                try allow.requireVisible()
                allow.click()
                try history.requireText("2+2")
                try await desktop.reopen(url: url)
                try allow.requireVisible()
                desktop.key(.escape)
                try allow.requireGone()
            }
        }
    }
}
