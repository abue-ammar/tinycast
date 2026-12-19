import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Onboarding")
    struct OnboardingTests {
        @Test func interruptingSetupRestartsTheWizardButClosingItCompletesSetup() async throws {
            try await EndToEnd.run(.onboarding) { desktop in
                let app = desktop.app
                try waitForWelcome(in: app)
                desktop.key(.return)
                try app.staticTexts["Paste in Active App"].requireVisible()
                app.terminate()
                app.launch()
                try waitForWelcome(in: app)
                try app.buttons[XCUIIdentifierCloseWindow].clickWhenReady()
                try desktop.search().requireText("")
                let welcome = app.staticTexts["Welcome to Tinycast"]
                try welcome.requireGone()
                try desktop.relaunch()
                try welcome.requireGone()
            }
        }

        @Test func navigatingBackFromPasteSetupReturnsToWelcome() async throws {
            try await EndToEnd.run(.onboarding) { desktop in
                let app = desktop.app
                try waitForWelcome(in: app)
                desktop.key(.escape)
                let welcome = app.staticTexts["Welcome to Tinycast"]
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
                let primary = app.buttons["onboarding.primary"]
                let skip = app.buttons["Skip"]
                try waitForWelcome(in: app)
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
                try app.staticTexts["Welcome to Tinycast"].requireGone()
                try primary.requireGone()
            }
        }

        private func waitForWelcome(in app: XCUIApplication) throws {
            try app.staticTexts["Welcome to Tinycast"].requireVisible()
            // The wizard can enter the accessibility tree behind the previous app.
            app.activate()
            let next = app.buttons["onboarding.primary"]
            try #require(next.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
    }
}
