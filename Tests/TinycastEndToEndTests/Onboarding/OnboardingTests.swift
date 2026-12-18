import Testing
import XCUIAutomation

@MainActor
@Suite("Onboarding", .enabled(if: EndToEnd.isSelected, "Run the UI test separately to take desktop focus."))
struct OnboardingTests {
    @Test func navigatingBackFromPasteSetupReturnsToWelcome() async throws {
        try await EndToEnd.run { app in
            let welcome = app.staticTexts["Welcome to Tinycast"]
            try #require(welcome.waitForExistence(timeout: 10))
            app.buttons["onboarding.primary"].click()
            let pasteSetup = app.staticTexts["Paste in Active App"]
            try #require(pasteSetup.waitForExistence(timeout: 5))
            app.buttons["onboarding.back"].click()
            #expect(welcome.waitForExistence(timeout: 5))
            #expect(pasteSetup.waitForNonExistence(timeout: 5))
        }
    }
}
