import Foundation
import Testing

@testable import Tinycast

/// Settings' defaults edits round-trip through the main app without losing or echoing a value.
@MainActor
struct SharedStateMirrorTests {
    /// Every message either role sent, in order, for the test to deliver by hand.
    @MainActor
    final class Outbox {
        var states: [SharedDefaultsState] = []
        var edits: [SharedDefaultsEdit] = []
    }

    private static let aliasesKey = "launcherAliases"

    private let main: ScratchDefaults
    private let settings: ScratchDefaults
    private let outbox = Outbox()
    private let owner: SharedDefaultsMirror
    private let peer: SharedDefaultsMirror

    init() throws {
        main = try ScratchDefaults("mirror-main")
        settings = try ScratchDefaults("mirror-settings")
        for store in [main, settings] {
            store.defaults.set(["existing": "existing", "removed": "old"], forKey: Self.aliasesKey)
        }
        let outbox = outbox
        owner = SharedDefaultsMirror(
            role: .main, defaults: main.defaults, domainName: main.name, reload: {}
        ) {
            if case .defaultsState(let state) = $0 { outbox.states.append(state) }
        }
        peer = SharedDefaultsMirror(
            role: .settings, defaults: settings.defaults, domainName: settings.name, reload: {}
        ) {
            if case .defaultsEdit(let edit) = $0 { outbox.edits.append(edit) }
        }
        owner.start()
        peer.start()
    }

    private func aliases(in store: ScratchDefaults) -> [String: String]? {
        store.defaults.dictionary(forKey: Self.aliasesKey) as? [String: String]
    }

    /// The main app edits one alias while Settings edits another and drops a third.
    private func crossFirstEdits() throws {
        main.defaults.set(["existing": "main edit", "removed": "old"], forKey: Self.aliasesKey)
        owner.flush()
        settings.defaults.set(["existing": "existing", "added": "first edit"], forKey: Self.aliasesKey)
        peer.apply(try #require(outbox.states.first))
    }

    /// The main app takes Settings' first edit while Settings is already making its second.
    private func acknowledgeFirstEditDuringSecond() throws {
        owner.apply(try #require(outbox.edits.first))
        settings.defaults.set(["existing": "main edit", "added": "second edit"], forKey: Self.aliasesKey)
        peer.apply(try #require(outbox.states.last))
    }

    private func acknowledgeLatestEdit() throws {
        owner.apply(try #require(outbox.edits.last))
        peer.apply(try #require(outbox.states.last))
    }

    // MARK: Dictionaries

    @Test func anIncomingUpdatePreservesAPendingEditAndRemoval() throws {
        try crossFirstEdits()
        #expect(aliases(in: settings) == ["existing": "main edit", "added": "first edit"])
    }

    @Test func anAcknowledgementPreservesAnEditMadeWhileTheEarlierOneWasInFlight() throws {
        try crossFirstEdits()
        try acknowledgeFirstEditDuringSecond()
        #expect(aliases(in: settings) == ["existing": "main edit", "added": "second edit"])
    }

    @Test func bothStoresConvergeAfterAcknowledgement() throws {
        try crossFirstEdits()
        try acknowledgeFirstEditDuringSecond()
        try acknowledgeLatestEdit()
        let expected = ["existing": "main edit", "added": "second edit"]
        #expect(aliases(in: main) == expected)
        #expect(aliases(in: settings) == expected)
    }

    @Test func appliedStatesDoNotEcho() throws {
        try crossFirstEdits()
        try acknowledgeFirstEditDuringSecond()
        try acknowledgeLatestEdit()
        peer.flush()
        owner.flush()
        #expect(outbox.edits.count == 2)
        #expect(outbox.states.count == 3)
    }

    // MARK: Scalars

    /// Each side sets the same switch the other way before either hears from the other.
    private func crossSwitchEdits() throws {
        main.defaults.set(false, forKey: "switch")
        settings.defaults.set(true, forKey: "switch")
        owner.flush()
        peer.apply(try #require(outbox.states.last))
    }

    @Test func aPendingScalarStaysVisibleUntilAcknowledged() throws {
        try crossSwitchEdits()
        #expect(settings.defaults.bool(forKey: "switch"))
    }

    @Test func aScalarConflictResolvesInTheMainAppsEditOrder() throws {
        try crossSwitchEdits()
        try acknowledgeLatestEdit()
        #expect(main.defaults.bool(forKey: "switch"))
        #expect(settings.defaults.bool(forKey: "switch"))
    }
}
