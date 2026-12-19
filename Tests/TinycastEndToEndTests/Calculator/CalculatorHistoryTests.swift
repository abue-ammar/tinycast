import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Calculator History")
    struct CalculatorHistoryTests {
        @Test(arguments: Launch.palettes)
        func chainingAppendsToTheAnswerAndSavesTheOriginalOnce(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                desktop.app.typeText("2+2")
                try desktop.app.staticTexts["4"].requireVisible()
                desktop.key(.return, .command)
                desktop.app.typeText("*3")
                try desktop.search().requireText("4*3")
                try desktop.app.staticTexts["12"].requireVisible()
                try desktop.relaunch()
                try desktop.launch("Calculator History")
                let entries = desktop.app.staticTexts.matching(identifier: "2+2")
                try entries.firstMatch.requireVisible()
                #expect(entries.count == 1)
                try desktop.app.staticTexts["4*3"].requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func deleteOneCancelClearThenClearTheRemainingEntries(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, prepare: Self.writeHistory) { desktop in
                try desktop.launch("Calculator History")
                let rows = desktop.app.staticTexts
                try rows["13+14"].requireVisible()
                try rows["52+21"].requireVisible()
                try desktop.action("Delete Entry")
                try rows["13+14"].requireGone()
                try rows["52+21"].requireVisible()

                try desktop.relaunch()
                try desktop.launch("Calculator History")
                try rows["52+21"].requireVisible()
                try rows["13+14"].requireGone()
                let clear = desktop.app.buttons["Clear History"]
                try desktop.action("Delete All Entries")
                try clear.requireVisible()
                desktop.key(.escape)
                try clear.requireGone()
                try rows["52+21"].requireVisible()
                try rows["35+42"].requireVisible()
                try desktop.action("Delete All Entries")
                try clear.requireVisible()
                desktop.key(.return)
                try clear.requireGone()
                try rows["No calculations yet"].requireVisible()
                try desktop.relaunch()
                try desktop.launch("Calculator History")
                try rows["No calculations yet"].requireVisible()
            }
        }

        private static func writeHistory(in support: URL) throws {
            let rows = [("13+14", "27"), ("52+21", "73"), ("35+42", "77")].map { expression, result in
                ["id": UUID().uuidString, "expression": expression, "result": result, "createdAt": 0]
                    as [String: Any]
            }
            try JSONSerialization.data(withJSONObject: rows)
                .write(to: support.appending(path: "calculator-history.json"))
        }
    }
}
