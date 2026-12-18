import Foundation
import Testing

@testable import Tinycast

extension SystemActionsSuite {
    @Suite("Commands")
    struct SystemActionTests {
        static let confirmed: Set<SystemAction.ID> = [.restart, .shutDown, .logOut, .emptyTrash, .quitAllApps]

        @Test func theCatalogHoldsEveryAgreedActionOnceInOrder() {
            #expect(SystemActionCatalog.all.count == 32)
            #expect(SystemActionCatalog.all.map(\.id) == SystemAction.ID.allCases)
        }

        @Test func namesAreUniqueAndNoNameOrSymbolIsEmpty() {
            let actions = SystemActionCatalog.all
            #expect(Set(actions.map { $0.name.lowercased() }).count == actions.count)
            #expect(actions.allSatisfy { !$0.name.isEmpty })
            #expect(actions.allSatisfy { !$0.sfSymbol.isEmpty })
        }

        @Test(arguments: SystemActionCatalog.all)
        func anActionRoundTripsThroughItsNamespacedIDs(_ action: SystemAction) {
            #expect(action.entryID == "system-action:" + action.id.rawValue)
            #expect(SystemActionCatalog.action(forEntryID: action.entryID) == action)
            #expect(SystemActionCatalog.action(id: action.id) == action)
        }

        @Test func anUnknownEntryIDIsRejected() {
            #expect(SystemActionCatalog.action(forEntryID: "system-action:unknown") == nil)
        }

        @Test func onlyTheAgreedDisruptiveActionsConfirm() {
            let confirming = SystemActionCatalog.all.filter { $0.confirmation != .none }.map(\.id)
            #expect(Set(confirming) == Self.confirmed)
        }

        @Test(arguments: SystemActionCatalog.all.filter { copy(of: $0.confirmation) != nil })
        func aFixedConfirmationCarriesItsCopy(_ action: SystemAction) throws {
            let copy = try #require(Self.copy(of: action.confirmation))
            #expect(!copy.title.isEmpty)
            #expect(!copy.message.isEmpty)
        }

        @Test func onlyEmptyTrashDefersItsConfirmationToFinder() {
            let deferring = SystemActionCatalog.all.filter {
                if case .followsFinder = $0.confirmation { true } else { false }
            }
            #expect(deferring.map(\.id) == [.emptyTrash])
        }

        @Test func quitAllBuildsItsCopyFromTheTargetCount() {
            #expect(SystemActionCatalog.action(id: .quitAllApps).confirmation == .computed)
        }

        @Test func quitAllExceptFrontmostStaysOutOfScope() {
            #expect(!SystemActionCatalog.all.contains { $0.id.rawValue == "quit-all-apps-except-frontmost" })
        }

        @Test func microphoneMuteIsItsOwnDirectRowApartFromOutputMute() {
            let microphone = SystemActionCatalog.action(id: .toggleMicrophoneMute)
            #expect(microphone.name == "Toggle Microphone Mute")
            #expect(microphone.sfSymbol == "mic.slash.fill")
            #expect(microphone.entryID == "system-action:toggle-microphone-mute")
            #expect(microphone.confirmation == .none, "it runs straight from a global hotkey")
        }

        private static func copy(
            of confirmation: SystemAction.Confirmation
        ) -> (title: String, message: String)? {
            switch confirmation {
            case .required(let title, let message), .followsFinder(let title, let message): (title, message)
            case .none, .computed: nil
            }
        }
    }
}
