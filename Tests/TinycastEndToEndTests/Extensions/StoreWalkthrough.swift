import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Store walkthrough")
    struct StoreWalkthrough {
        @Test(arguments: Launch.palettes)
        func storeFromRootWhileDisabled(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["extensionsEnabled": "NO"]) { desktop in
                try desktop.launch("Store")
                try desktop.search("extensionStore").requireText("")
                try desktop.button(startingWith: "Manage Extensions").requireVisible()
                desktop.key(.escape)
                try desktop.search().requireText("Store")
            }
        }

        @Test(
            .enabled(
                if: ProcessInfo.processInfo.environment["TINYCAST_TEST_COFFEE_STORE"] == "1",
                "TINYCAST_TEST_COFFEE_STORE=1 checks the published Coffee listing."))
        func backFromLiveListingRestoresSearchAndFocus() async throws {
            try await EndToEnd.run(.expanded, preferences: ["extensionsEnabled": "YES"]) { desktop in
                try desktop.launch("Store")
                let search = desktop.search("extensionStore")
                try search.requireText("")
                desktop.app.typeText("sleep blockers")
                try search.requireText("sleep blockers")
                try #require(desktop.button(startingWith: "Show Details").waitForExistence(timeout: 20))
                desktop.key(.return)
                try desktop.app.staticTexts["Keeps your Mac awake"].firstMatch.requireVisible()
                try desktop.button(startingWith: "Install").requireVisible()
                desktop.key(.escape)
                try search.requireText("sleep blockers")
                desktop.key(.delete)
                try search.requireText("sleep blocker")
            }
        }
    }
}
