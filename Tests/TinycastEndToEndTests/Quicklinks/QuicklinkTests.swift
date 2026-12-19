import Testing
import XCUIAutomation

extension DesktopTests {
    @MainActor
    @Suite("Quicklinks")
    struct QuicklinkTests {
        private let features = ["quicklinksEnabled": "YES", "notesEnabled": "YES"]

        @Test(arguments: Launch.palettes)
        func returnRequiresAValueAndEscapeLeavesTheFieldBeforeClearingRootSearch(
            _ layout: Launch
        ) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Create Quicklink")
                try saveLink(
                    desktop, template: #"{argument name="Topic"}-{argument name="Suffix" default="draft"}"#)
                let launcher = desktop.search()
                try launcher.requireText("Create Quicklink")
                desktop.key(.escape)
                try launcher.requireText("")
                desktop.app.typeText("Memo link")
                let topic = desktop.app.textFields["Topic"]
                let suffix = desktop.app.textFields["Suffix"]
                try topic.requireText("")
                desktop.key(.return)
                desktop.app.typeText("First")
                try topic.requireText("First")
                desktop.key(.tab)
                desktop.app.typeText("Second")
                try suffix.requireText("Second")
                desktop.key(.tab, .shift)
                desktop.key(.escape)
                try launcher.requireText("Memo link")
                try topic.requireText("First")
                try suffix.requireText("Second")
                desktop.key(.escape)
                try launcher.requireText("")
                desktop.key(.escape)
                try launcher.requireGone()

                try await desktop.reopen()
                try launcher.requireText("")
                desktop.app.typeText("Memo link")
                try topic.requireText("")
                try suffix.requireText("")
                desktop.key(.tab)
                desktop.app.typeText("New idea")
                try topic.requireText("New idea")
                desktop.key(.return)
                try desktop.note.requireText("New idea-draft")
            }
        }

        @Test(arguments: Launch.palettes)
        func arrowsAtFieldEdgesAndTabPastTheLastFieldReturnFocusToSearch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Create Quicklink")
                try saveLink(desktop, template: #"{argument name="Topic"}-{argument name="Suffix"}"#)
                let search = desktop.search()
                try search.requireText("Create Quicklink")
                desktop.key(.escape)
                try search.requireText("")
                desktop.app.typeText("Memo link")
                let topic = desktop.app.textFields["Topic"]
                let suffix = desktop.app.textFields["Suffix"]
                try topic.requireText("")
                desktop.key(.rightArrow)
                desktop.app.typeText("First")
                try topic.requireText("First")
                desktop.key(.rightArrow)
                desktop.app.typeText("Last")
                try suffix.requireText("Last")
                desktop.key(.tab)
                desktop.command("a")
                desktop.app.typeText("Memo")
                try search.requireText("Memo")
                desktop.key(.tab, .shift)
                desktop.command("a")
                desktop.app.typeText("New")
                try suffix.requireText("New")
                desktop.key(.tab, .shift)
                desktop.key(.leftArrow, .command)
                desktop.key(.leftArrow)
                desktop.command("a")
                desktop.app.typeText("Done")
                try search.requireText("Done")
            }
        }

        @Test(arguments: Launch.palettes)
        func optionSearchEscapesInLayersAndReturnsFocusToTheChoice(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Search Quicklinks")
                let browser = desktop.search("quicklinks")
                try browser.requireText("")
                desktop.command("n")
                try saveLink(
                    desktop, template: #"{argument name="Topic"}-{argument name="Color" options="Red,Blue"}"#)
                try browser.requireText("")
                desktop.app.typeText("Memo")
                try browser.requireText("Memo")
                desktop.command("e")
                let editor = desktop.app.textViews["Quicklink link"]
                try editor.requireVisible()
                desktop.command("a")
                desktop.app.typeText("Discard")
                try editor.requireText("Discard")
                desktop.key(.escape)
                try browser.requireText("Memo")
                desktop.key(.return)
                desktop.app.typeText("Sky")
                try desktop.app.textFields["Topic"].requireText("Sky")
                desktop.key(.tab)
                desktop.key(.return)
                let menu = desktop.app.textFields["Search…"]
                try menu.requireText("")
                desktop.app.typeText("Red")
                try menu.requireText("Red")
                desktop.key(.escape)
                try menu.requireText("")
                desktop.key(.escape)
                try menu.requireGone()
                try browser.requireText("Memo")
                desktop.key(.space)
                try menu.requireText("")
                desktop.app.typeText("Blue")
                try menu.requireText("Blue")
                desktop.key(.return)
                try menu.requireGone()
                try desktop.app.buttons["Color"].requireText("Blue")
                desktop.key(.return)
                try desktop.note.requireText("Sky-Blue")
            }
        }

        @Test(arguments: Launch.palettes)
        func aLinkCreatedInTheBrowserAcceptsAnArgumentFromRootAfterRelaunch(_ layout: Launch) async throws {
            try await EndToEnd.run(layout, preferences: features) { desktop in
                try desktop.launch("Search Quicklinks")
                let browser = desktop.search("quicklinks")
                try browser.requireText("")
                desktop.command("n")
                try saveLink(
                    desktop, command: "calculator-history", template: #"{argument name="Expression"}"#)
                try browser.requireText("")
                try desktop.app.staticTexts["Memo link"].requireVisible()
                try desktop.relaunch()
                try desktop.find("Memo link")
                let field = desktop.app.textFields["Expression"]
                try field.requireText("")
                desktop.key(.tab)
                desktop.app.typeText("2+3")
                try field.requireText("2+3")
                desktop.key(.return)
                try desktop.search("calculatorHistory").requireText("2+3")
                try desktop.app.staticTexts["5"].requireVisible()
            }
        }

        private func saveLink(_ desktop: Desktop, command: String = "create-note", template: String) throws {
            let link = "tinycast-dev-e2e://command/\(command)?fallbackText=" + template
            let field = desktop.app.textViews["Quicklink link"]
            try field.requireText("")
            desktop.app.typeText(link)
            try field.requireText(link)
            desktop.key(.tab)
            desktop.app.typeText("Memo link")
            try desktop.app.textFields["Quicklink name"].requireText("Memo link")
            desktop.key(.return, .command)
            try field.requireGone()
        }
    }
}
