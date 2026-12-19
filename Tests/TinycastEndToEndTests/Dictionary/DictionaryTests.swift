import CoreServices
import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Define Word")
    struct DictionaryTests {
        @Test(arguments: Launch.palettes)
        func downKeepsTheLookupAndEscapeClearsBeforeGoingBack(_ layout: Launch) async throws {
            try await EndToEnd.run(layout) { desktop in
                let term = "ocean"
                let available = await hasDefinition(for: term)
                try desktop.launch("Define Word")
                let search = desktop.search("dictionary")
                try search.requireText("")
                desktop.app.typeText(term)
                try search.requireText(term)
                let result =
                    available
                    ? desktop.button(startingWith: "Copy Definition")
                    : desktop.app.staticTexts["No definition found"]
                try result.requireVisible()
                if available {
                    try desktop.app.staticTexts["dictionary.headword"].firstMatch.requireVisible()
                }
                desktop.key(.downArrow)
                try search.requireText(term)
                try result.requireVisible()
                desktop.key(.escape)
                try search.requireText("")
                try desktop.app.staticTexts["Type a word to define"].requireVisible()
                desktop.key(.escape)
                try desktop.search().requireText("Define Word")
            }
        }

        // Dictionary.app's enabled dictionaries differ across Macs.
        @concurrent private func hasDefinition(for term: String) async -> Bool {
            let range = CFRange(location: 0, length: term.utf16.count)
            return DCSCopyTextDefinition(nil, term as CFString, range)?.takeRetainedValue() != nil
        }
    }
}
