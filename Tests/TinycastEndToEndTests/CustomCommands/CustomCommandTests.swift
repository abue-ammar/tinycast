import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Custom Commands")
    struct CustomCommandTests {
        @Test(arguments: Launch.palettes)
        func requiredArgumentsPrecedeConfirmationAndAnEmptyOptionalKeepsItsPosition(
            _ layout: Launch
        ) async throws {
            // The argument domain seeds the command library with the JSON bytes for [].
            let preferences = ["customCommandsEnabled": "YES", "customCommands": "<5b5d>"]
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                try desktop.launch("Search Custom Commands")
                let browser = desktop.search("customCommands")
                try browser.requireText("")
                try #require(!desktop.app.staticTexts["Join words"].exists)
                let output = desktop.support.appending(path: "command-output.txt")
                try createCommand(desktop, output: output)
                try browser.requireText("")
                desktop.app.typeText("Join words")
                try browser.requireText("Join words")
                desktop.command("e")
                let name = desktop.app.textFields["Command name"]
                try name.requireText("Join words")
                desktop.command("a")
                desktop.app.typeText("Discard")
                try name.requireText("Discard")
                desktop.key(.escape)
                try browser.requireText("Join words")
                let first = desktop.app.textFields["First"]
                let middle = desktop.app.textFields["Middle"]
                let last = desktop.app.textFields["Last"]
                try first.requireText("")
                desktop.key(.return)
                desktop.app.typeText("One two")
                try first.requireText("One two")
                desktop.key(.return)
                desktop.app.typeText("Three")
                try middle.requireText("")
                try last.requireText("Three")
                desktop.key(.return)
                let confirm = desktop.app.buttons["Run"]
                try confirm.requireVisible()
                desktop.key(.escape)
                try confirm.requireGone()
                try desktop.app.textViews.firstMatch.requireGone()
                #expect(!FileManager.default.fileExists(atPath: output.path))

                try await desktop.reopen()
                try desktop.launch("Join words")
                try first.requireText("")
                desktop.app.typeText("North east")
                try first.requireText("North east")
                desktop.key(.tab)
                desktop.key(.tab)
                desktop.app.typeText("South")
                try last.requireText("South")
                desktop.key(.return)
                try confirm.requireVisible()
                desktop.key(.return)
                try confirm.requireGone()
                try desktop.app.textViews.firstMatch.requireText("North east||South")
                #expect(try String(contentsOf: output, encoding: .utf8) == "North east||South")
            }
        }

        private func createCommand(_ desktop: Desktop, output: URL) throws {
            desktop.command("n")
            let name = desktop.app.textFields["Command name"]
            try name.requireText("")
            desktop.app.typeText("Join words")
            try name.requireText("Join words")
            desktop.key(.tab)
            desktop.key(.tab)
            // Appending exposes an unintended earlier run even if its output arrived after Escape.
            let path = output.path.replacingOccurrences(of: "'", with: #"'\''"#)
            let script = #"printf '%s|%s|%s' "$@" | /usr/bin/tee -a '\#(path)'"#
            desktop.app.typeText(script)
            try desktop.app.textViews["Shell command"].requireText(script)

            // Tab through Run In and Choose to reach Add Argument.
            for _ in 0..<3 { desktop.key(.tab) }
            for (index, title) in ["First", "Middle", "Last"].enumerated() {
                desktop.key(.space)
                let field = desktop.app.textFields.matching(identifier: "Argument name").element(
                    boundBy: index)
                try field.requireText("")
                desktop.app.typeText(title)
                try field.requireText(title)
                desktop.key(.tab)
                if title == "Middle" { desktop.key(.space) }
                desktop.key(.tab)
                desktop.key(.tab)
            }
            // At the three-argument limit, the focus ring skips Add Argument.
            desktop.key(.tab)
            desktop.key(.tab)
            desktop.key(.space)
            desktop.key(.tab)
            desktop.key(.tab)
            desktop.key(.space)
            desktop.key(.return, .command)
            try name.requireGone()
        }
    }
}
