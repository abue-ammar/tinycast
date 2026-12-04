import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExtensionSnapshotStoreTests {
    private static let clock = ExtensionCommandID(extensionID: "hello", command: "clock")
    private static let logRun = ExtensionCommandID(extensionID: "hello", command: "log-run")
    private static let forecast = ExtensionCommandID(extensionID: "weather", command: "forecast")
    private static let menu = ExtensionUI.MenuBar(title: "10:42", image: .symbol("clock"), sections: [])

    private let scratch: ScratchDirectory

    private var fileURL: URL { scratch.url.appending(path: "extension-snapshots.json") }

    init() throws {
        scratch = try ScratchDirectory("extension-snapshots")
    }

    @Test func whatACommandShowedIsReadBackByTheNextStore() async {
        let store = ExtensionSnapshotStore(fileURL: fileURL)
        let refreshed = Date(timeIntervalSinceReferenceDate: 800_000_000)
        store.setMenuBar(Self.menu, for: Self.clock)
        store.setSubtitle("Runs: 2", for: Self.logRun)
        store.setLastRefresh(refreshed, of: Self.logRun)
        await until { ExtensionSnapshotStore(fileURL: fileURL).lastRefresh(of: Self.logRun) != nil }
        let next = ExtensionSnapshotStore(fileURL: fileURL)
        #expect(next.menuBar(for: Self.clock) == Self.menu)
        #expect(next.subtitle(for: Self.logRun) == "Runs: 2")
        #expect(next.lastRefresh(of: Self.logRun) == refreshed)
    }

    @Test func aClearedSubtitleIsGone() {
        let store = ExtensionSnapshotStore(fileURL: fileURL)
        store.setSubtitle("Runs: 2", for: Self.logRun)
        store.setSubtitle(nil, for: Self.logRun)
        #expect(store.subtitle(for: Self.logRun) == nil)
    }

    @Test func removingAnExtensionKeepsTheOthers() async {
        let store = ExtensionSnapshotStore(fileURL: fileURL)
        store.setMenuBar(Self.menu, for: Self.clock)
        store.setSubtitle("Runs: 2", for: Self.logRun)
        store.setSubtitle("12°", for: Self.forecast)
        store.remove(extensionID: "hello")
        #expect(store.menuBar(for: Self.clock) == nil)
        #expect(store.subtitle(for: Self.logRun) == nil)
        #expect(store.subtitle(for: Self.forecast) == "12°")
        await until {
            let next = ExtensionSnapshotStore(fileURL: fileURL)
            return next.menuBar(for: Self.clock) == nil && next.subtitle(for: Self.forecast) == "12°"
        }
    }

    private func until(_ condition: () -> Bool) async {
        while !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }
}
