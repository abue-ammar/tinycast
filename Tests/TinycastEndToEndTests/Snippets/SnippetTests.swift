import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Snippets")
    struct SnippetTests {
        private let features = ["snippetsEnabled": "YES", "notesEnabled": "YES"]

        @Test(arguments: Launch.palettes)
        func undoAfterInsertingFromTheMenuKeepsTheTypedText(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Create Snippet")
                let template = desktop.app.textViews["Snippet template"]
                try template.requireText("")
                desktop.app.typeText("Hello")
                try template.requireText("Hello")
                try desktop.button(startingWith: "Insert Placeholder").clickWhenReady()
                try desktop.button(startingWith: "{date}").clickWhenReady()
                try template.requireText("Hello{date}")
                desktop.command("z")
                try template.requireText("Hello")
                desktop.command("z", shift: true)
                try template.requireText("Hello{date}")
                desktop.app.typeText("!")
                try template.requireText("Hello{date}!")
            }
        }

        @Test(arguments: Launch.palettes)
        func createEditCancelAndExpandFromSearchIntoTheOriginalNote(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Create Note")
                try desktop.note.requireText("")
                try await desktop.reopen()
                try desktop.launch("Search Snippets")
                let browser = desktop.search("snippets")
                try browser.requireText("")
                desktop.command("n")
                let template = desktop.app.textViews["Snippet template"]
                try template.requireText("")
                desktop.app.typeText("Hello {argument}!")
                desktop.key(.return, .command)
                try template.requireText("Hello {argument}!")
                desktop.key(.tab)
                desktop.app.typeText("Greeting")
                try desktop.app.textFields["Snippet name"].requireText("Greeting")
                desktop.key(.return, .command)
                try browser.requireText("")

                desktop.app.typeText("Greeting")
                try browser.requireText("Greeting")
                desktop.command("e")
                try template.requireText("Hello {argument}!")
                desktop.command("a")
                desktop.app.typeText("Discard me")
                try template.requireText("Discard me")
                desktop.key(.escape)
                try browser.requireText("Greeting")
                desktop.key(.return)
                let expand = desktop.app.buttons["Expand"]
                try expand.requireVisible()
                desktop.app.typeText("Ada")
                desktop.key(.return)
                try expand.requireGone()
                try desktop.note.requireText("Hello Ada!")
                desktop.command("z")
                try desktop.note.requireText("")
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeCancelsArgumentsAndRetryCollectsTextChoicesAndDefaults(_ layout: Launch) async throws {
            let template =
                #"{argument name="Name"}: {argument name="Color" options="Red,Blue"} "#
                + #"{argument name="Name"} {argument name="Count" default="one"}"#
            try await EndToEnd.run(
                layout, preferences: features,
                prepare: { support in
                    try writeSnippet("Ribbon", template: template, in: support)
                }
            ) { desktop in
                try desktop.launch("Create Note")
                try desktop.note.requireText("")
                desktop.app.typeText("Keep ")
                try desktop.note.requireText("Keep ")
                try await desktop.reopen()
                try desktop.launch("Ribbon")
                let expand = desktop.app.buttons["Expand"]
                let name = desktop.app.textFields.firstMatch
                try expand.requireVisible()
                desktop.app.typeText("Discard")
                try name.requireText("Discard")
                desktop.key(.escape)
                try expand.requireGone()
                try desktop.note.requireText("Keep ")

                try await desktop.reopen()
                try desktop.launch("Ribbon")
                try expand.requireVisible()
                try name.requireText("")
                desktop.app.typeText("Ada")
                desktop.key(.tab)
                desktop.key(.downArrow)
                desktop.key(.tab, .shift)
                desktop.command("a")
                desktop.app.typeText("Eve")
                try name.requireText("Eve")
                desktop.key(.return)
                try expand.requireGone()
                try desktop.note.requireText("Keep Eve: Blue Eve one")
            }
        }

        @Test(arguments: Launch.palettes)
        func nestedSnippetsPromptInOrderAndInsertEachAnswerLiterally(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout, preferences: features,
                prepare: { support in
                    try writeSnippet("Salute", template: #"Hi {argument name="Name"}"#, in: support)
                    try writeSnippet(
                        "Invitation",
                        template: #"{snippet:Salute}, {argument name="When"} for {argument name="Name"}"#,
                        in: support)
                }
            ) { desktop in
                try desktop.launch("Create Note")
                try desktop.note.requireText("")
                try await desktop.reopen()
                try desktop.launch("Invitation")
                let expand = desktop.app.buttons["Expand"]
                try expand.requireVisible()
                desktop.app.typeText("Ada")
                desktop.key(.tab)
                desktop.app.typeText("{date}")
                desktop.key(.tab)
                desktop.command("a")
                desktop.app.typeText("Eve")
                desktop.key(.return)
                try expand.requireGone()
                try desktop.note.requireText("Hi Eve, {date} for Eve")
            }
        }

        @Test(arguments: Launch.palettes)
        func selectionAndCursorPlaceholdersReplaceOnlyTheSelectedText(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout, preferences: features,
                prepare: { support in
                    try writeSnippet("Wrap Text", template: "[{selection}]{cursor}!", in: support)
                }
            ) { desktop in
                try desktop.launch("Create Note")
                let editor = desktop.note
                try editor.requireText("")
                desktop.app.typeText("Before word")
                desktop.key(.leftArrow, [.option, .shift])
                try await desktop.reopen()
                try desktop.launch("Wrap Text")
                try editor.requireText("Before [word]!")
                desktop.app.typeText(" here")
                try editor.requireText("Before [word] here!")
            }
        }

        @Test(arguments: Launch.palettes)
        func renamingKeepsTheFileIdentityUntilDeletionIsConfirmed(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout, preferences: features,
                prepare: { try writeSnippet("Greeting", template: "Hello there", in: $0) }
            ) { desktop in
                try desktop.launch("Search Snippets")
                let search = desktop.search("snippets")
                let title = desktop.app.staticTexts["Welcome"]
                let file = desktop.support.appending(path: "Snippets/Greeting.md")
                try desktop.app.staticTexts["Greeting"].requireVisible()
                desktop.command("e")
                try desktop.app.textViews["Snippet template"].requireText("Hello there")
                desktop.key(.tab)
                desktop.command("a")
                desktop.app.typeText("Welcome")
                try desktop.app.textFields["Snippet name"].requireText("Welcome")
                desktop.key(.return, .command)
                try search.requireText("")
                try title.requireVisible()
                try desktop.app.staticTexts["Greeting"].requireGone()
                // Snippet identity is the path. A rename edits the Markdown front matter in place.
                let names = try FileManager.default.contentsOfDirectory(
                    atPath: file.deletingLastPathComponent().path)
                #expect(names.filter { $0.hasSuffix(".md") } == ["Greeting.md"])
                #expect(try String(contentsOf: file, encoding: .utf8).contains("Welcome"))
                try desktop.relaunch()
                try desktop.launch("Search Snippets")
                try title.requireVisible()
                let confirm = desktop.app.buttons["Delete"]
                try desktop.action("Delete Snippet")
                try confirm.requireVisible()
                desktop.key(.escape)
                try confirm.requireGone()
                try title.requireVisible()
                #expect(FileManager.default.fileExists(atPath: file.path))
                try desktop.action("Delete Snippet")
                try confirm.requireVisible()
                desktop.key(.return)
                try desktop.app.staticTexts["No snippets yet"].requireVisible()
                #expect(!FileManager.default.fileExists(atPath: file.path))
            }
        }

        private func writeSnippet(_ name: String, template: String, in support: URL) throws {
            let folder = support.appending(path: "Snippets")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try template.write(to: folder.appending(path: "\(name).md"), atomically: true, encoding: .utf8)
        }
    }
}
