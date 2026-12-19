import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Onboarding")
    struct OnboardingTests {
        @Test func navigatingBackFromPasteSetupReturnsToWelcome() async throws {
            try await EndToEnd.run(.onboarding) { desktop in
                let app = desktop.app
                let welcome = app.staticTexts["Welcome to Tinycast"]
                try welcome.requireVisible()
                desktop.key(.escape)
                try welcome.requireVisible()
                app.buttons["onboarding.primary"].click()
                let pasteSetup = app.staticTexts["Paste in Active App"]
                try pasteSetup.requireVisible()
                desktop.key(.escape)
                try pasteSetup.requireVisible()
                app.buttons["onboarding.back"].click()
                try welcome.requireVisible()
                try pasteSetup.requireGone()
            }
        }
    }
}
