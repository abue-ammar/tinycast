import Foundation
import SQLite3
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Search Visibility")
    struct VisibilityTests {
        @Test(arguments: Launch.palettes)
        func disabledCommandsAndQuicklinksDisappearFromBothSearchSurfaces(_ layout: Launch) async throws {
            let commands = """
                [
                  {"id":"\(UUID())","name":"Cobalt One","command":"true","isEnabled":true},
                  {"id":"\(UUID())","name":"Cobalt Two","command":"true","isEnabled":false}
                ]
                """
            let data = commands.utf8.map { String(format: "%02x", $0) }.joined()
            let preferences = [
                "quicklinksEnabled": "YES", "customCommandsEnabled": "YES", "customCommands": "<\(data)>"
            ]
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                // Let the app create its own schema before inserting the two test links.
                desktop.app.terminate()
                try insertLinks(in: desktop.support)
                try desktop.relaunch()
                let rows = desktop.app.staticTexts
                desktop.app.typeText("Cobalt")
                try desktop.search().requireText("Cobalt")
                try rows["Cobalt One"].requireVisible()
                try rows["Cobalt Three"].requireVisible()
                try rows["Cobalt Two"].requireGone()
                try rows["Cobalt Four"].requireGone()

                desktop.key(.escape)
                try desktop.launch("Search Quicklinks")
                try desktop.search("quicklinks").requireText("")
                try rows["Cobalt Three"].requireVisible()
                try rows["Cobalt Four"].requireGone()
                desktop.key(.escape)
                try desktop.search().requireText("Search Quicklinks")
                desktop.key(.escape)
                try desktop.launch("Search Custom Commands")
                try desktop.search("customCommands").requireText("")
                try rows["Cobalt One"].requireVisible()
                try rows["Cobalt Two"].requireGone()
            }
        }

        private func insertLinks(in support: URL) throws {
            let url = support.appending(path: "quicklinks.sqlite3")
            var database: OpaquePointer?
            defer { sqlite3_close(database) }
            try #require(sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
            let insert = """
                INSERT INTO quicklinks (id, name, link, created_at, is_enabled) VALUES
                    ('\(UUID())', 'Cobalt Three', 'tinycast-dev-e2e://command/calculator-history', 0, 1),
                    ('\(UUID())', 'Cobalt Four', 'tinycast-dev-e2e://command/calculator-history', 0, 0)
                """
            try #require(sqlite3_exec(database, insert, nil, nil, nil) == SQLITE_OK)
        }

        @Test(arguments: Launch.palettes)
        func switchingOffFeaturesRemovesTheirCommandsFromSearch(_ layout: Launch) async throws {
            let disabled = ["notesEnabled": "NO", "snippetsEnabled": "NO", "emojiEnabled": "NO"]
            try await EndToEnd.run(layout, preferences: disabled) { desktop in
                let commands = [
                    "Show Notes", "Search Notes", "Create Note", "Search Snippets", "Create Snippet",
                    "Search Emoji & Symbols"
                ]
                for name in commands {
                    desktop.app.typeText(name)
                    try desktop.search().requireText(name)
                    try desktop.app.staticTexts["Run Shell Command"].firstMatch.requireVisible()
                    try desktop.app.staticTexts[name].requireGone()
                    desktop.key(.escape)
                    try desktop.search().requireText("")
                }
                try desktop.find("Calculator History")
            }
        }
    }
}
