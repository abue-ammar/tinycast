import AppKit
import SQLite3
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Clipboard History")
    struct ClipboardHistoryTests {
        @Test(
            .enabled(if: EndToEnd.testClipboard, "Live capture needs an empty Mac clipboard."),
            arguments: Launch.palettes)
        func aNewCopyAppearsInTheOpenList(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["clipboardEnabled": "YES"]) { desktop in
                try desktop.launch("Clipboard History")
                try desktop.search("clipboard").requireText("")
                // swiftlint:disable:next test_shared_pasteboard
                let board = NSPasteboard.general
                let initial = board.changeCount
                try #require(
                    board.types?.isEmpty != false && board.changeCount == initial,
                    "Live capture requires an empty clipboard and never replaces existing items.")
                let sample = "Receipt " + UUID().uuidString
                board.prepareForNewContents(with: .currentHostOnly)
                try #require(board.setString(sample, forType: .string))
                let written = board.changeCount
                defer {
                    if board.changeCount == written, board.string(forType: .string) == sample {
                        board.prepareForNewContents(with: .currentHostOnly)
                    }
                }
                try desktop.app.scrollViews.firstMatch.staticTexts[sample].firstMatch.requireVisible()
            }
        }

        @Test(arguments: Launch.palettes)
        func filteringPinningAndClearingKeepThePinnedEntry(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["clipboardEnabled": "YES"]) { desktop in
                desktop.app.terminate()
                try seedHistory(in: desktop.support)
                try desktop.relaunch()
                try desktop.launch("Clipboard History")
                let search = desktop.search("clipboard")
                try search.requireText("")
                let rows = desktop.app.scrollViews.firstMatch.staticTexts
                let first = rows["Cobalt receipt"]
                let second = rows["Amber receipt"]
                try first.requireVisible()
                try second.requireVisible()
                try #require(second.frame.midY < first.frame.midY)
                desktop.app.typeText("Cobalt")
                try search.requireText("Cobalt")
                try first.requireVisible()
                try second.requireGone()
                try desktop.action("Pin Entry")
                desktop.key(.escape)
                try search.requireText("")
                try second.requireVisible()
                try #require(first.frame.midY < second.frame.midY)

                let confirm = desktop.app.buttons["Delete All"]
                try desktop.action("Delete All Entries")
                try confirm.requireVisible()
                desktop.key(.escape)
                try confirm.requireGone()
                try first.requireVisible()
                try second.requireVisible()
                try desktop.action("Delete All Entries")
                try confirm.clickWhenReady()
                try confirm.requireGone()
                try second.requireGone()
                try first.requireVisible()
                try desktop.relaunch()
                try desktop.launch("Clipboard History")
                try first.requireVisible()
                try second.requireGone()
                desktop.command("k")
                try desktop.button(startingWith: "Unpin Entry").requireVisible()
            }
        }

        private func seedHistory(in support: URL) throws {
            let file = support.appending(path: "clipboard.sqlite3")
            var database: OpaquePointer?
            defer { sqlite3_close(database) }
            try #require(sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
            let insert = """
                INSERT INTO items (id, kind, text, created_at) VALUES
                    ('\(UUID())', 'text', 'Cobalt receipt', unixepoch() - 2),
                    ('\(UUID())', 'text', 'Amber receipt', unixepoch() - 1)
                """
            try #require(sqlite3_exec(database, insert, nil, nil, nil) == SQLITE_OK)
        }
    }
}
