import Foundation
import Testing

@testable import Tinycast

extension CustomCommandsSuite {
    /// Runs real `/bin/zsh`, so every check on its output is relative to the shell it finds.
    @MainActor
    @Suite("Commands", .timeLimit(.minutes(1)))
    struct CustomCommandTests {
        let scratch: ScratchDirectory
        let scratchDefaults: ScratchDefaults
        var defaults: UserDefaults { scratchDefaults.defaults }

        init() throws {
            scratch = try ScratchDirectory("custom-commands")
            scratchDefaults = try ScratchDefaults("custom-commands")
        }

        // MARK: - Editor

        @Test func aNewEditorStartsOnItsNameAndCannotSave() {
            let editor = CustomCommandEditorSession(command: nil)
            #expect(editor.focusedField == .name)
            #expect(!editor.canSave)
        }

        @Test func aNewEditorPreservesCommandDefaults() {
            let editor = CustomCommandEditorSession(command: nil)
            #expect(editor.draft().isEnabled)
            #expect(editor.draft().showsInRootSearch)
            #expect(!editor.loadsShellEnvironment)
            #expect(!editor.requiresConfirmation)
            #expect(!editor.showsConfirmation)
            #expect(!editor.showsOutput)
            #expect(editor.arguments.isEmpty)
            #expect(editor.workingDirectory.isEmpty)
            #expect(editor.iconSymbol == nil)
        }

        @Test(arguments: [("   ", "/usr/bin/true"), ("Test Command", "\n ")])
        func aWhitespaceOnlyNameOrScriptCannotSave(_ name: String, _ script: String) {
            let editor = CustomCommandEditorSession(command: nil)
            editor.name = name
            editor.shellCommand = script
            #expect(!editor.canSave)
        }

        @Test func aNamedNonemptyScriptCanSave() {
            let editor = CustomCommandEditorSession(command: nil)
            editor.name = "Test Command"
            editor.shellCommand = "/usr/bin/true"
            #expect(editor.canSave)
        }

        @Test func shiftTabWrapsToTheLastOptionAndTabWrapsBackToTheName() {
            let editor = CustomCommandEditorSession(command: nil)
            editor.advanceFocus(backwards: true)
            #expect(editor.focusedField == .output)
            editor.advanceFocus(backwards: false)
            #expect(editor.focusedField == .name)
        }

        @Test func addingAnArgumentFocusesItsName() throws {
            let editor = Self.editorAtTheArgumentCap()
            #expect(editor.focusedField == .argumentName(try #require(editor.arguments.last).id))
        }

        @Test func theEditorEnforcesTheArgumentCapAndTabSkipsAdd() {
            let editor = Self.editorAtTheArgumentCap()
            let ids = editor.arguments.map(\.id)
            editor.addArgument()
            #expect(editor.arguments.map(\.id) == ids)
            #expect(!editor.focusOrder.contains(.addArgument))
        }

        @Test func removingAFocusedArgumentKeepsItsNeighboursAndFocusesItsSuccessor() {
            let editor = Self.editorAtTheArgumentCap()
            let ids = editor.arguments.map(\.id)
            editor.focusedField = .removeArgument(ids[1])
            editor.removeArgument(id: ids[1])
            #expect(editor.arguments.map(\.id) == [ids[0], ids[2]])
            #expect(editor.focusedField == .argumentName(ids[2]))
            #expect(editor.focusOrder.contains(.addArgument))
        }

        @Test func removingTheLastArgumentFocusesAdd() {
            let editor = Self.editorAtTheArgumentCap()
            let ids = editor.arguments.map(\.id)
            editor.focusedField = .removeArgument(ids[1])
            editor.removeArgument(id: ids[1])
            editor.removeArgument(id: ids[2])
            editor.removeArgument(id: ids[0])
            #expect(editor.focusedField == .addArgument)
        }

        @Test func editingCarriesEveryExistingField() {
            #expect(CustomCommandEditorSession(command: Self.source).draft() == Self.source)
        }

        @Test func tabReachesRootSearchVisibilityBeforeTheExecutionOptions() {
            let editor = CustomCommandEditorSession(command: Self.source)
            editor.focusedField = .rootSearch
            editor.advanceFocus(backwards: false)
            #expect(editor.focusedField == .shellEnvironment)
        }

        @Test func editingPreservesTheUUIDAndTheEnabledFlag() {
            let editor = CustomCommandEditorSession(command: Self.source)
            editor.name = "Renamed"
            editor.shellCommand = "/usr/bin/true"
            #expect(editor.draft().id == Self.source.id)
            #expect(!editor.draft().isEnabled)
        }

        // MARK: - Store

        @Test func addTrimsTheNameAndCommandAndKeepsTheFlags() throws {
            let added = try CustomCommandStore(defaults: defaults).add(Self.sleepDisplays)
            #expect(added.name == "Sleep Displays")
            #expect(added.command == "/usr/bin/pmset displaysleepnow")
            #expect(added.requiresConfirmation)
            #expect(CustomCommand.id(fromEntryID: added.entryID) == added.id)
        }

        @Test func aNameDifferingOnlyInCaseIsRejected() throws {
            let store = CustomCommandStore(defaults: defaults)
            try store.add(Self.sleepDisplays)
            #expect(throws: CustomCommandValidationError.duplicateName) {
                try store.add(CustomCommand(name: "sleep displays", command: "/usr/bin/true"))
            }
        }

        @Test func anUpdateKeepsTheIDAppliesTheDraftAndClearsAFlagItLeftOut() throws {
            let store = CustomCommandStore(defaults: defaults)
            let added = try store.add(Self.sleepDisplays)
            try store.update(
                CustomCommand(
                    id: added.id, name: "Sleep Screens", command: "/usr/bin/true", loadsShellEnvironment: true
                ))
            let updated = try #require(store.command(id: added.id))
            #expect(updated.name == "Sleep Screens")
            #expect(updated.loadsShellEnvironment)
            #expect(!updated.requiresConfirmation)
        }

        @Test func disablingIsStoredHidesTheCommandFromTheBrowserAndKeepsEveryField() throws {
            let store = CustomCommandStore(defaults: defaults)
            let added = try store.add(CustomCommand(name: "Sleep Screens", command: "/usr/bin/true"))
            #expect(added.isEnabled)
            store.setEnabled(false, id: added.id)
            #expect(store.command(id: added.id)?.isEnabled == false)
            #expect(store.matching("").isEmpty)
            #expect(store.command(id: added.id)?.command == "/usr/bin/true")
        }

        @Test func hidingFromRootSearchIsStoredAndLeavesItEnabledInTheBrowser() throws {
            let store = CustomCommandStore(defaults: defaults)
            let added = try store.add(CustomCommand(name: "Sleep Screens", command: "/usr/bin/true"))
            #expect(added.showsInRootSearch)
            store.setShowsInRootSearch(false, id: added.id)
            #expect(store.matching("").map(\.id) == [added.id])
            #expect(store.command(id: added.id)?.showsInRootSearch == false)
            #expect(store.command(id: added.id)?.isEnabled == true)
        }

        @Test(arguments: [("  SCREENS\n", true), ("/usr/bin/true", false), ("No such command", false)])
        func browserSearchMatchesTheNameIgnoringCaseAndOuterWhitespaceButNeverTheScript(
            _ query: String, _ matches: Bool
        ) throws {
            let store = CustomCommandStore(defaults: defaults)
            let added = try store.add(CustomCommand(name: "Sleep Screens", command: "/usr/bin/true"))
            #expect(store.matching(query).map(\.id) == (matches ? [added.id] : []))
        }

        @Test func commandsSurviveAReloadWithTheirFlags() throws {
            let store = CustomCommandStore(defaults: defaults)
            let added = try store.add(Self.sleepDisplays)
            store.setShowsInRootSearch(false, id: added.id)
            #expect(CustomCommandStore(defaults: defaults).commands == store.commands)
        }

        /// Settings' own process writes the same defaults; the main app's copy adopts them.
        @Test func aReloadAdoptsAnotherWritersLibraryAndFiresOnlyOnAChange() throws {
            let store = CustomCommandStore(defaults: defaults)
            try store.add(Self.sleepDisplays)
            let peer = CustomCommandStore(defaults: defaults)
            var changes = 0
            peer.onChange = { _ in changes += 1 }
            try store.add(CustomCommand(name: "From Settings", command: "/usr/bin/true"))
            peer.reload()
            #expect(peer.commands == store.commands)
            peer.reload()
            #expect(changes == 1)
        }

        /// `replace` runs the import sanitizer, which must carry every flag through.
        @Test func anImportPreservesEveryFlagAndTrimsAnArgumentName() throws {
            let store = CustomCommandStore(defaults: defaults)
            store.replace(with: [
                CustomCommand(
                    name: "Imported", command: "/usr/bin/true", loadsShellEnvironment: true,
                    requiresConfirmation: true,
                    showsConfirmation: true,
                    arguments: [CustomCommandArgument(name: "  Query  ", isOptional: true)],
                    showsOutput: true)
            ])
            let imported = try #require(store.commands.first)
            #expect(imported.loadsShellEnvironment)
            #expect(imported.requiresConfirmation)
            #expect(imported.showsConfirmation)
            #expect(imported.showsOutput)
            #expect(imported.arguments == [CustomCommandArgument(name: "Query", isOptional: true)])
        }

        @Test func aBlankArgumentIsDroppedWithoutLosingTheCommand() {
            let store = CustomCommandStore(defaults: defaults)
            store.replace(with: [Self.blanks])
            #expect(store.commands.first?.arguments == [CustomCommandArgument(name: "Kept")])
        }

        @Test func aRecordWrittenBeforeArgumentsAndFlagsExistedStillLoadsEnabledAndShown() throws {
            let legacy = #"[{"id":"\#(UUID().uuidString)","name":"Legacy","command":"/usr/bin/true"}]"#
            defaults.set(Data(legacy.utf8), forKey: "customCommands")
            let loaded = try #require(CustomCommandStore(defaults: defaults).commands.first)
            #expect(loaded.name == "Legacy")
            #expect(loaded.isEnabled)
            #expect(loaded.showsInRootSearch)
        }

        @Test func aBatchAddIsOneCommitThatDropsNamesCollidingWithTheLibraryOrTheBatch() {
            let store = CustomCommandStore(defaults: defaults)
            store.replace(with: [Self.blanks])
            var commits = 0
            store.onChange = { _ in commits += 1 }
            let added = store.add(contentsOf: [
                CustomCommand(name: "One", command: "/usr/bin/true"),
                CustomCommand(name: "blanks", command: "/usr/bin/true"),
                CustomCommand(name: "Two", command: "/usr/bin/true"),
                CustomCommand(name: "one", command: "/usr/bin/false")
            ])
            #expect(added == 2)
            #expect(commits == 1)
            #expect(store.commands.map(\.name) == ["Blanks", "One", "Two"])
        }

        @Test func anIconAndAFolderAreTrimmedAndKept() throws {
            let store = CustomCommandStore(defaults: defaults)
            store.replace(with: [
                CustomCommand(
                    name: "Iconned", command: "/usr/bin/true", workingDirectory: "  ~/Developer  ",
                    iconSymbol: "  hammer  ")
            ])
            let command = try #require(store.commands.first)
            #expect(command.iconSymbol == "hammer")
            #expect(command.workingDirectory == "~/Developer")
        }

        @Test func aBlankFolderMeansHomeAndNoIconFallsBackToTheSharedGlyph() throws {
            let store = CustomCommandStore(defaults: defaults)
            store.replace(with: [
                CustomCommand(name: "Bare", command: "/usr/bin/true", workingDirectory: "   ")
            ])
            let command = try #require(store.commands.first)
            #expect(command.workingDirectory == nil)
            #expect(command.symbol == CustomCommand.sfSymbol)
        }

        // MARK: - Inline argument values

        @Test func fieldsAreKeyedByPositionSoASharedNameCannotCollide() {
            #expect((0..<2).map { CustomCommandArgument.fieldID(at: $0) } == ["$1", "$2"])
        }

        @Test(
            arguments: [
                (["$2": "swift"], nil),
                (["$1": "google"], ["google", ""]),
                (["$2": "swift", "$1": "google"], ["google", "swift"])
            ] as [([String: String], [String]?)])
        func valuesArriveInPositionOrderAndARequiredBlankHoldsTheRun(
            _ fields: [String: String], _ expected: [String]?
        ) {
            let search = CustomCommand(
                name: "Search", command: #"open "$1$2""#,
                arguments: [
                    CustomCommandArgument(name: "Query"),
                    CustomCommandArgument(name: "Query", isOptional: true)
                ])
            #expect(search.positionalValues(from: fields) == expected)
        }

        @Test func aCommandWithoutArgumentsIsAlwaysComplete() {
            #expect(CustomCommand(name: "Plain", command: "true").positionalValues(from: [:]) == [])
        }

        @Test func argumentsAreCappedAtThreeCountedAfterBlanksDrop() {
            let capped = CustomCommandArgument.sanitized(
                ["a", " ", "b", "c", "d"].map { CustomCommandArgument(name: $0) })
            #expect(capped.map(\.name) == ["a", "b", "c"])
        }

        // MARK: - Fixtures

        static let source = CustomCommand(
            name: "Original", command: #"printf '%s' "$1""#, isEnabled: false, showsInRootSearch: false,
            loadsShellEnvironment: true, requiresConfirmation: true, showsConfirmation: true,
            arguments: [CustomCommandArgument(name: "Query", isOptional: true)], showsOutput: true,
            workingDirectory: "~/Documents", iconSymbol: "hammer")

        static let sleepDisplays = CustomCommand(
            name: "  Sleep Displays  ", command: "  /usr/bin/pmset displaysleepnow  ",
            requiresConfirmation: true)

        static let blanks = CustomCommand(
            name: "Blanks", command: "/usr/bin/true",
            arguments: [CustomCommandArgument(name: "Kept"), CustomCommandArgument(name: "   ")])

        private static func editorAtTheArgumentCap() -> CustomCommandEditorSession {
            let editor = CustomCommandEditorSession(command: nil)
            editor.name = "Test Command"
            editor.shellCommand = "/usr/bin/true"
            for _ in 0..<CustomCommandArgument.limit { editor.addArgument() }
            return editor
        }
    }
}
