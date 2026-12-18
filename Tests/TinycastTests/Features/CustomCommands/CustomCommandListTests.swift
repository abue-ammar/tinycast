import Foundation
import Observation
import Testing

@testable import Tinycast

extension CustomCommandsSuite {
    @MainActor
    @Suite("List")
    struct CustomCommandListTests {
        private let scratch: ScratchDefaults
        private let store: CustomCommandStore
        private let palette = PaletteState()
        private let commands = RecordingCommands()

        init() throws {
            scratch = try ScratchDefaults("custom-command-list")
            store = CustomCommandStore(defaults: scratch.defaults)
        }

        @Test func anEmptyLibraryOffersCreation() {
            let screen = screen()
            #expect(screen.rows.isEmpty)
            #expect(screen.primaryActionTitle == "Create Custom Command")
            #expect(screen.emptyText == "No custom commands yet")
            #expect(screen.actions(at: 0)?.items.count == 1)
        }

        @Test func onlyEnabledCommandsAreRows() throws {
            let library = try library()
            #expect(screen().rows.map(\.id) == [library.alpha.id, library.beta.id])
        }

        @Test func anArgumentPromptLandsOnItsCommand() throws {
            let library = try library()
            palette.pendingArgumentEntryID = library.beta.entryID
            #expect(screen().landingSelection == 1)
        }

        @Test func rowActionsAddressTheRenderedRow() throws {
            let library = try library()
            let screen = screen()

            #expect(screen.actions(at: 1)?.header == library.beta.name)
            screen.activate(at: 1)
            #expect(commands.ran == library.beta.id)
            #expect(screen.perform(.edit, at: 1))
            #expect(commands.edited == library.beta.id)
        }

        @Test(arguments: [-1, 2])
        func aSelectionOutsideTheRowsCannotEdit(_ selection: Int) throws {
            _ = try library()
            let screen = screen()
            try #require(screen.rows.count == 2)

            #expect(!screen.perform(.edit, at: selection))
            #expect(commands.edited == nil)
        }

        @Test func aScreenKeepsTheResultsItWasBuiltWith() throws {
            let library = try library()
            palette.query = "Alpha"
            let filtered = screen()
            palette.query = "Beta"

            #expect(filtered.rows.map(\.id) == [library.alpha.id])
            #expect(filtered.actions(at: 0)?.header == library.alpha.name)
            #expect(screen().rows.map(\.id) == [library.beta.id])
        }

        @Test func buildingAScreenObservesTheLibrary() async throws {
            let library = try library()
            await confirmation("a library change invalidates the screen") { changed in
                withObservationTracking {
                    _ = screen()
                } onChange: {
                    changed()
                }
                store.setEnabled(false, id: library.beta.id)
            }
        }

        @Test func buildingAScreenObservesTheQuery() async throws {
            _ = try library()
            palette.query = "Beta"
            await confirmation("a query change invalidates the screen") { changed in
                withObservationTracking {
                    _ = screen()
                } onChange: {
                    changed()
                }
                palette.query = ""
            }
        }

        @Test func aMissingMatchDiffersFromALibraryWithNothingToRun() throws {
            let library = try library()
            palette.query = "Beta"
            store.setEnabled(false, id: library.beta.id)
            let unmatched = screen()
            #expect(unmatched.rows.isEmpty)
            #expect(unmatched.emptyText == "No matching commands")

            store.setEnabled(false, id: library.alpha.id)
            #expect(screen().emptyText == "No custom commands yet")
        }

        private func screen() -> CustomCommandListScreen {
            CustomCommandListScreen(
                store: store, coordinator: commands, vm: palette, metrics: .standard, openActions: {})
        }

        private func library() throws -> (alpha: CustomCommand, beta: CustomCommand) {
            let alpha = try store.add(CustomCommand(name: "Alpha", command: "alpha"))
            let beta = try store.add(CustomCommand(name: "Beta", command: "beta", showsInRootSearch: false))
            try store.add(CustomCommand(name: "Disabled", command: "disabled", isEnabled: false))
            return (alpha, beta)
        }

        @MainActor
        private final class RecordingCommands: CustomCommandHandling {
            private(set) var ran: UUID?
            private(set) var edited: UUID?

            func editCustomCommand(_ command: CustomCommand?) { edited = command?.id }
            func runCustomCommand(id: UUID, values: [String: String]) { ran = id }
            func deleteCustomCommand(id: UUID) async {}
        }
    }
}
