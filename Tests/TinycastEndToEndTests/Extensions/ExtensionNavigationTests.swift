import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Extension Navigation")
    struct ExtensionNavigationTests {
        @Test(
            .enabled(if: EndToEnd.helloPath != nil, "TINYCAST_TEST_HELLO_BUNDLE names a packed hello.tcext."),
            arguments: Launch.palettes)
        func backFromTaskDetailsRestoresTheFilteredListAndKeyboardFocus(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout, preferences: ["extensionsEnabled": "YES", "extensionDeveloperMode": "YES"],
                prepare: Self.installHello
            ) { desktop in
                try desktop.launch("Browse Sample Tasks")
                let search = desktop.search("extensionCommand")
                let view = desktop.button(startingWith: "View Task")
                try search.requireText("")
                try view.requireVisible()
                desktop.app.typeText("Sample Task")
                try search.requireText("Sample Task")
                for _ in 1..<13 { desktop.key(.downArrow) }
                let preview = desktop.app.descendants(matching: .any)["Task, 13"].firstMatch
                try preview.requireVisible()
                let row = desktop.app.scrollViews.staticTexts["Sample Task 13"].firstMatch
                try row.requireVisible()
                let position = row.frame.midY
                desktop.key(.return)
                try desktop.button(startingWith: "Edit Task").requireVisible()
                try preview.requireGone()
                desktop.key(.escape)
                try search.requireText("Sample Task")
                try view.requireVisible()
                try preview.requireVisible()
                try row.requireVisible()
                #expect(abs(row.frame.midY - position) <= 1)
                desktop.app.typeText(" 2")
                try search.requireText("Sample Task 2")
            }
        }

        private static func installHello(in support: URL) throws {
            let bundle = URL(filePath: try #require(EndToEnd.helloPath))
            let directory = support.appending(path: "DeveloperExtensions")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: directory.appending(path: "hello.tcext"), withDestinationURL: bundle)
        }
    }
}
