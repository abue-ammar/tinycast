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

        @Test func skippingOptionalSetupCompletesOnboardingAcrossRelaunch() async throws {
            try await EndToEnd.run(.onboarding) { desktop in
                let app = desktop.app
                let welcome = app.staticTexts["Welcome to Tinycast"]
                let primary = app.buttons["onboarding.primary"]
                let skip = app.buttons["Skip"]
                try welcome.requireVisible()
                primary.click()
                try app.staticTexts["Paste in Active App"].requireVisible()
                if skip.exists {
                    skip.click()
                } else {
                    try app.buttons["Next"].requireVisible()
                    primary.click()
                }
                try app.staticTexts["Import from Raycast"].requireVisible()
                skip.click()
                try app.buttons["Get Started"].requireVisible()
                primary.click()
                try desktop.search().requireText("")
                try desktop.relaunch()
                try welcome.requireGone()
                try primary.requireGone()
            }
        }
    }
}
