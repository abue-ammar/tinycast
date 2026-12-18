import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Shortcut")
    struct PaletteShortcutTests {
        struct Chord: CustomTestStringConvertible, Sendable {
            let testDescription: String
            var key: Character?
            var command = false
            var shift = false
            var option = false
            var control = false
            var delete = false
            let expected: PaletteShortcut?

            var shortcut: PaletteShortcut? {
                PaletteShortcut.resolve(
                    command: command, shift: shift, option: option, control: control, isDeleteKey: delete,
                    matches: { $0 == key })
            }
        }

        @Test(arguments: [
            Chord(
                testDescription: "⌘⌫ deletes the row", command: true, delete: true, expected: .commandDelete),
            Chord(testDescription: "a bare backspace stays with the field", delete: true, expected: nil),
            Chord(testDescription: "⌃⌫ is no row chord", control: true, delete: true, expected: nil),
            Chord(testDescription: "⌃X deletes the row", key: "x", control: true, expected: .delete),
            Chord(
                testDescription: "⌃⇧X deletes everything", key: "x", shift: true, control: true,
                expected: .deleteAll),
            Chord(
                testDescription: "an extra ⌘ still reads ⌃X", key: "x", command: true, control: true,
                expected: .delete),
            Chord(testDescription: "⌘X stays with the search field", key: "x", command: true, expected: nil)
        ])
        func deletion(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            Chord(
                testDescription: "⇧⌘C copies the file", key: "c", command: true, shift: true,
                expected: .copyFile),
            Chord(
                testDescription: "⌥⌘C copies the name", key: "c", command: true, option: true,
                expected: .copyName
            ),
            Chord(
                testDescription: "⌃⌘C copies the path", key: "c", command: true, control: true,
                expected: .copyPath),
            Chord(
                testDescription: "bare ⌘C stays with the search field", key: "c", command: true, expected: nil
            ),
            Chord(
                testDescription: "Shift is read first when several second modifiers are held",
                key: "c", command: true, shift: true, option: true, control: true, expected: .copyFile),
            Chord(
                testDescription: "Option is read before Control", key: "c", command: true, option: true,
                control: true, expected: .copyName),
            Chord(
                testDescription: "⇧⌘V pastes the file", key: "v", command: true, shift: true,
                expected: .pasteFile
            ),
            Chord(
                testDescription: "bare ⌘V stays with the search field", key: "v", command: true, expected: nil
            ),
            Chord(
                testDescription: "⇧⌘T copies an image's text", key: "t", command: true, shift: true,
                expected: .copyText),
            Chord(
                testDescription: "bare ⌘T stays with the search field", key: "t", command: true, expected: nil
            ),
            Chord(
                testDescription: "an extra Option still reads ⇧⌘T", key: "t", command: true, shift: true,
                option: true, expected: .copyText)
        ])
        func copyingAndPasting(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            Chord(
                testDescription: "⌘Y is the Quick Look chord", key: "y", command: true, expected: .quickLook),
            Chord(
                testDescription: "an extra Shift still reads ⌘Y", key: "y", command: true, shift: true,
                expected: .quickLook),
            Chord(
                testDescription: "⌘O opens the row in its own app", key: "o", command: true,
                expected: .openInApp),
            Chord(
                testDescription: "⇧⌘O is not the open chord", key: "o", command: true, shift: true,
                expected: nil),
            Chord(
                testDescription: "⌘I shows the row's details", key: "i", command: true, expected: .showDetails
            ),
            Chord(
                testDescription: "⇧⌘I is not the details chord", key: "i", command: true, shift: true,
                expected: nil),
            Chord(
                testDescription: "⇧⌘F toggles a favorite", key: "f", command: true, shift: true,
                expected: .toggleFavorite),
            Chord(
                testDescription: "an extra Control still reads ⇧⌘F", key: "f", command: true, shift: true,
                control: true, expected: .toggleFavorite),
            Chord(
                testDescription: "⌘F shows the row in Finder", key: "f", command: true,
                expected: .showInFinder),
            Chord(
                testDescription: "⇧⌘H hides the row", key: "h", command: true, shift: true,
                expected: .hideFromSearch),
            Chord(testDescription: "⌘H is not the hide chord", key: "h", command: true, expected: nil)
        ])
        func actingOnTheRow(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            Chord(
                testDescription: "⌃⇧Q quits the app", key: "q", shift: true, control: true, expected: .quit),
            Chord(testDescription: "⌃Q is not the quit chord", key: "q", control: true, expected: nil),
            Chord(
                testDescription: "⌃⌥⇧Q force quits the app", key: "q", shift: true, option: true,
                control: true,
                expected: .forceQuit),
            Chord(
                testDescription: "⌃⇧M minimizes the window", key: "m", shift: true, control: true,
                expected: .minimizeWindow),
            Chord(
                testDescription: "⌘M stays the app menu's Minimize", key: "m", command: true, expected: nil),
            Chord(
                testDescription: "⌃⇧H hides the app", key: "h", shift: true, control: true, expected: .hideApp
            ),
            Chord(testDescription: "⌘R restarts the app", key: "r", command: true, expected: .restart),
            Chord(
                testDescription: "an extra Shift still reads ⌘R", key: "r", command: true, shift: true,
                expected: .restart)
        ])
        func controllingTheRowsApp(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            Chord(
                testDescription: "⌘J continues Quick AI in AI Chat", key: "j", command: true,
                expected: .continueInChat),
            Chord(testDescription: "⌘N starts a new one", key: "n", command: true, expected: .newItem),
            Chord(
                testDescription: "⇧⌘N is not the new-item chord", key: "n", command: true, shift: true,
                expected: nil),
            Chord(testDescription: "⌘E edits the row", key: "e", command: true, expected: .edit),
            Chord(testDescription: "typing E stays with the field", key: "e", expected: nil),
            Chord(
                testDescription: "⇧⌘E is not the edit chord", key: "e", command: true, shift: true,
                expected: nil),
            Chord(
                testDescription: "⌥⌘E is not the edit chord", key: "e", command: true, option: true,
                expected: nil
            ),
            Chord(
                testDescription: "⌃⌘E is not the edit chord", key: "e", command: true, control: true,
                expected: nil),
            Chord(testDescription: "⌘D duplicates the row", key: "d", command: true, expected: .duplicate),
            Chord(
                testDescription: "⇧⌘D is not the duplicate chord", key: "d", command: true, shift: true,
                expected: nil),
            Chord(
                testDescription: "⌥⌘, opens the screen's settings", key: ",", command: true, option: true,
                expected: .settings),
            Chord(testDescription: "⌘, stays the app's own Settings", key: ",", command: true, expected: nil)
        ])
        func creatingAndEditing(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            Chord(testDescription: "⌘K belongs to the Actions menu", key: "k", command: true, expected: nil),
            Chord(testDescription: "⌘P belongs to the header filter", key: "p", command: true, expected: nil),
            Chord(testDescription: "typing is never a chord", key: "a", expected: nil)
        ])
        func otherOwnersKeepTheirKeys(_ chord: Chord) {
            #expect(chord.shortcut == chord.expected)
        }

        @Test(arguments: [
            PaletteShortcut.copyFile, .copyName, .copyPath, .copyText, .pasteFile, .quickLook, .openInApp,
            .showDetails, .toggleFavorite, .hideFromSearch, .quit, .forceQuit, .minimizeWindow, .hideApp,
            .restart, .edit, .duplicate, .showInFinder
        ])
        func theCompactBarSkips(_ shortcut: PaletteShortcut) {
            #expect(shortcut.requiresExpanded)
        }

        @Test(arguments: [
            PaletteShortcut.commandDelete, .delete, .deleteAll, .pin, .favoriteSlot(0), .continueInChat,
            .newItem, .settings, .copyCalculation
        ])
        func theCompactBarAlsoActsOn(_ shortcut: PaletteShortcut) {
            #expect(!shortcut.requiresExpanded)
        }

        @Test(arguments: [
            PaletteShortcut.delete, .deleteAll, .copyFile, .copyName, .copyPath, .copyText, .copyCalculation,
            .quickLook, .openInApp, .showDetails, .toggleFavorite, .hideFromSearch, .minimizeWindow, .newItem,
            .settings, .edit, .duplicate, .showInFinder
        ])
        func anOpenMenuClosesFor(_ shortcut: PaletteShortcut) {
            #expect(shortcut.closesMenu)
        }

        @Test(arguments: [
            PaletteShortcut.commandDelete, .pasteFile, .quit, .forceQuit, .hideApp, .restart, .pin,
            .favoriteSlot(0), .continueInChat
        ])
        func anOpenMenuStaysOpenFor(_ shortcut: PaletteShortcut) {
            #expect(!shortcut.closesMenu)
        }
    }
}
