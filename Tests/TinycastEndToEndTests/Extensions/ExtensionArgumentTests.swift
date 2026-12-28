import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Native Extensions")
    struct ExtensionArgumentTests {
        @Test(arguments: Launch.palettes)
        func editingAndLeavingAnArgumentPreservesTheDraftUntilTheSearchChanges(_ layout: Launch) async throws
        {
            try await EndToEnd.run(
                layout,
                preferences: [
                    "extensionsEnabled": "YES", "extensionDeveloperMode": "YES", "popToRootTimeout": "90"
                ],
                prepare: Self.installManifest
            ) { desktop in
                let search = desktop.search()
                desktop.app.typeText("Draft inspector")
                let topic = desktop.app.textFields["Topic"]
                let mode = desktop.app.buttons["Display"]
                let token = desktop.app.secureTextFields["Token"]
                try topic.requireText("")
                try mode.requireText("Brief")
                try token.requireText("")
                desktop.key(.return)
                desktop.app.typeText("Sample")
                try topic.requireText("Sample")
                desktop.key(.tab)
                desktop.key(.space)
                let menu = desktop.app.textFields["Search…"]
                try menu.requireText("")
                desktop.app.typeText("Full")
                try menu.requireText("Full")
                desktop.key(.return)
                try menu.requireGone()
                try mode.requireText("Full")
                desktop.key(.tab)
                desktop.app.typeText("example")
                try #require(token.hasSecureInput)
                desktop.key(.escape)
                try search.requireText("Draft inspector")
                try topic.requireText("Sample")
                try mode.requireText("Full")
                try #require(token.hasSecureInput)
                desktop.command("w")
                try search.requireGone()
                try await desktop.reopen()
                try search.requireText("Draft inspector")
                try topic.requireText("")
                try mode.requireText("Brief")
                try token.requireText("")
                desktop.key(.return)
                desktop.app.typeText("Second")
                try topic.requireText("Second")
                desktop.key(.tab)
                desktop.key(.tab)
                desktop.app.typeText("example")
                try #require(token.hasSecureInput)
                desktop.key(.escape)
                desktop.key(.escape)
                try search.requireText("")
                desktop.app.typeText("Draft inspector")
                try topic.requireText("")
                try mode.requireText("Brief")
                try token.requireText("")
            }
        }

        // Discovery only needs a manifest. No extension executable runs in this keyboard test.
        private static func installManifest(in support: URL) throws {
            let resources = support.appending(path: "DeveloperExtensions/draft.tcext/Contents/Resources")
            try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
            let manifest = """
                {
                  "api": "1.0", "id": "draft", "name": "Draft", "version": "1.0.0",
                  "description": "Input fixture", "author": {"name": "Tinycast", "github": "tinycast"},
                  "icon": { "symbol": "doc.fill" }, "categories": [], "permissions": [], "preferences": [],
                  "commands": [{
                    "name": "inspect", "title": "Draft inspector", "mode": "view",
                    "arguments": [
                      {"name": "topic", "title": "Topic", "required": true},
                      {"name": "display", "title": "Display", "type": "choice",
                       "options": ["Brief", "Full"], "default": "Brief"},
                      {"name": "token", "title": "Token", "type": "secure", "required": true}
                    ]
                  }]
                }
                """
            try manifest.write(
                to: resources.appending(path: "extension.json"), atomically: true, encoding: .utf8)
        }
    }
}

private extension XCUIElement {
    var hasSecureInput: Bool { (value as? String)?.isEmpty == false }
}
