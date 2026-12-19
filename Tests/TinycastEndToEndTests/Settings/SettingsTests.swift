import AppKit
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Settings")
    struct SettingsTests {
        @Test(arguments: Launch.palettes)
        func closingTheMainAppAlsoEndsItsSettingsProcess(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let main = try #require(instances.first)
                desktop.command(",")
                try desktop.search().requireGone()
                try await waitFor { instances.contains { $0 != main && $0.isActive } }
                let child = try #require(instances.first { $0 != main })
                #expect(instances.count == 2)
                #expect(child.activationPolicy == .regular)
                desktop.app.terminate()
                try await waitFor { child.isTerminated }
                try desktop.relaunch()
                #expect(instances.count == 1)
            }
        }

        @Test(arguments: Launch.palettes)
        func turningOffEmojiClosesThePickerAndSurvivesRelaunch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["settingsFileEnabled": "YES"]) { desktop in
                let file = desktop.home.appending(path: ".config/tinycast-dev.e2e/settings.json")
                let name = "Search Emoji & Symbols"
                try desktop.launch(name)
                try desktop.search("emoji").requireText("")
                try await waitFor { FileManager.default.fileExists(atPath: file.path) }
                try Data(#"{"emoji":{"enabled":false}}"#.utf8).write(to: file, options: .atomic)
                try desktop.search("emoji").requireGone()
                try desktop.search().requireText("")
                desktop.app.typeText(name)
                try desktop.app.staticTexts["Run Shell Command"].firstMatch.requireVisible()
                try desktop.app.staticTexts[name].requireGone()

                // Leave the saved switch as the only source of the value at launch.
                try Data("{}".utf8).write(to: file, options: .atomic)
                try desktop.relaunch()
                desktop.app.typeText(name)
                try desktop.app.staticTexts["Run Shell Command"].firstMatch.requireVisible()
                try desktop.app.staticTexts[name].requireGone()
                try Data(#"{"emoji":{"enabled":true}}"#.utf8).write(to: file, options: .atomic)
                try desktop.app.staticTexts[name].requireVisible()
                desktop.key(.return)
                try desktop.search("emoji").requireText("")
            }
        }

        private var instances: [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: EndToEnd.bundleID)
        }

        private func waitFor(
            _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
        ) async throws {
            let deadline = ContinuousClock.now + .seconds(4)
            while !condition() && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            try #require(condition(), sourceLocation: sourceLocation)
        }
    }
}
