import Foundation
import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Notes")
    struct NotesTests {
        @Test(arguments: Launch.palettes)
        func creatingFromEmptyNotesAndCancellingTrashKeepsTheDraft(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["notesEnabled": "YES"]) { desktop in
                try desktop.launch("Show Notes")
                let empty = desktop.app.staticTexts["No Notes"]
                try empty.requireVisible()
                let create = desktop.app.buttons["notes.empty.create"]
                try create.requireVisible()
                create.click()
                try desktop.note.requireText("")
                try empty.requireGone()
                desktop.app.typeText("First draft")
                try desktop.note.requireText("First draft")
                desktop.command("p")
                let search = desktop.app.textFields["Search Notes"]
                try search.requireText("")
                desktop.app.typeText("First draft")
                try search.requireText("First draft")
                try desktop.app.staticTexts["First draft"].firstMatch.requireVisible()
                desktop.key(.delete, .command)
                let trash = desktop.app.buttons["Move to Trash"]
                try trash.requireVisible()
                desktop.key(.escape)
                try trash.requireGone()
                try desktop.note.requireText("First draft")
                try desktop.relaunch()
                try desktop.launch("Show Notes")
                try desktop.note.requireText("First draft")
            }
        }

        @Test(arguments: Launch.palettes)
        func formattingUndoRedoAndReopeningKeepTheSameMarkdown(_ layout: Launch) async throws {
            try await EndToEnd.run(
                layout, preferences: ["notesEnabled": "YES", "notesRendersMarkdown": "YES"]
            ) { desktop in
                try desktop.launch("Create Note")
                let editor = desktop.note
                try editor.requireText("")
                desktop.app.typeText("North")
                desktop.command("a")
                desktop.command("b")
                try editor.requireText("**North**")
                desktop.command("z")
                try editor.requireText("North")
                desktop.command("z", shift: true)
                try editor.requireText("**North**")
                desktop.key(.escape)
                try editor.requireGone()

                try await desktop.reopen()
                try desktop.launch("Show Notes")
                try editor.requireText("**North**")
                let directory = desktop.support.appending(path: "Notes")
                let files = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: nil
                ).filter { $0.pathExtension == "md" }
                try #require(files.count == 1)
                #expect(try String(contentsOf: files[0], encoding: .utf8) == "**North**")
                desktop.command("z")
                try editor.requireText("North")
                desktop.command("w")
                try editor.requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeDismissesNoteSearchBeforeTheEditorAndReturnSwitchesNotes(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["notesEnabled": "YES"]) { desktop in
                try desktop.launch("Create Note")
                let editor = desktop.note
                try editor.requireText("")
                desktop.app.typeText("North")
                try editor.requireText("North")
                desktop.command("n")
                try editor.requireText("")
                desktop.app.typeText("South")
                try editor.requireText("South")

                let search = desktop.app.textFields["Search Notes"]
                desktop.command("p")
                try search.requireText("")
                desktop.app.typeText("North")
                try search.requireText("North")
                desktop.key(.escape)
                try search.requireGone()
                try editor.requireText("South")
                desktop.app.typeText("!")
                try editor.requireText("South!")
                desktop.command("p")
                try search.requireText("")
                desktop.app.typeText("North")
                try search.requireText("North")
                try desktop.app.staticTexts["North"].requireVisible()
                desktop.key(.return)
                try search.requireGone()
                try editor.requireText("North")
                desktop.key(.rightArrow, .command)
                desktop.app.typeText("?")
                try editor.requireText("North?")
                desktop.command("z")
                try editor.requireText("North")
                desktop.command("p")
                try search.requireText("")
                desktop.app.typeText("South")
                try search.requireText("South")
                desktop.key(.return)
                try editor.requireText("South!")
                desktop.key(.escape)
                try editor.requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeDismissesFindWithoutLosingTheNote(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: ["notesEnabled": "YES"]) { desktop in
                try desktop.launch("Create Note")
                let editor = desktop.note
                try editor.requireText("")
                desktop.app.typeText("One two one")
                desktop.command("f")
                let find = desktop.app.searchFields.firstMatch
                try find.requireVisible()
                desktop.app.typeText("two")
                try find.requireText("two")
                desktop.key(.escape)
                try find.requireGone()
                try editor.requireText("One two one")
                desktop.key(.rightArrow, .command)
                desktop.app.typeText("!")
                try editor.requireText("One two one!")
                desktop.key(.escape)
                try editor.requireGone()
            }
        }

        private let formatting = [
            "notesEnabled": "YES", "notesRendersMarkdown": "YES", "notesShowsFormattingBar": "YES"
        ]

        @Test(arguments: Launch.palettes)
        func theFormattingShortcutAndButtonPersistExpansionAcrossLaunches(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: formatting) { desktop in
                try desktop.launch("Create Note")
                try desktop.note.requireText("")
                desktop.app.typeText("North")
                let toggle = desktop.app.buttons["Formatting"]
                let heading = desktop.app.buttons["Heading"]
                try toggle.requireText("Collapsed")
                try heading.requireGone()
                desktop.app.typeKey("t", modifierFlags: [.command, .option])
                try toggle.requireText("Expanded")
                try heading.requireVisible()
                try desktop.relaunch()
                try desktop.launch("Show Notes")
                try desktop.note.requireText("North")
                try toggle.requireText("Expanded")
                try heading.requireVisible()
                try toggle.clickWhenReady()
                try toggle.requireText("Collapsed")
                try heading.requireGone()
                try desktop.relaunch()
                try desktop.launch("Show Notes")
                try toggle.requireText("Collapsed")
                try heading.requireGone()
            }
        }

        @Test(arguments: Launch.palettes)
        func escapeClosesTheHeadingMenuWithoutApplyingAnEdit(_ layout: Launch) async throws {
            var preferences = formatting
            preferences["notesFormattingBarExpanded"] = "YES"
            try await EndToEnd.run(layout, preferences: preferences) { desktop in
                try desktop.launch("Create Note")
                let editor = desktop.note
                try editor.requireText("")
                desktop.app.typeText("North")
                let heading = desktop.app.buttons["Heading"]
                try heading.clickWhenReady()
                let level = desktop.app.buttons["Heading 2"]
                try level.requireVisible()
                desktop.key(.escape)
                try level.requireGone()
                try editor.requireText("North")
                try heading.clickWhenReady()
                try level.clickWhenReady()
                try editor.requireText("## North")
                desktop.command("z")
                try editor.requireText("North")
            }
        }
    }
}
