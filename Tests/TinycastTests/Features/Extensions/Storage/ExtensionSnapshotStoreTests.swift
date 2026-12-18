import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Storage {
    @MainActor
    @Suite("Snapshots", .timeLimit(.minutes(1)))
    struct ExtensionSnapshotStoreTests {
        private static let clock = ExtensionCommandID(extensionID: "hello", command: "clock")
        private static let logRun = ExtensionCommandID(extensionID: "hello", command: "log-run")
        private static let forecast = ExtensionCommandID(extensionID: "weather", command: "forecast")
        private static let lastSuccess = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private static let menu = ExtensionUI.MenuBar(
            title: "10:42", image: .symbol("clock"), persistence: .disk, lastSuccess: lastSuccess,
            sections: [])

        private let scratch: ScratchDirectory

        private var fileURL: URL { scratch.url.appending(path: "extension-snapshots.json") }

        init() throws {
            scratch = try ScratchDirectory("extension-snapshots")
        }

        @Test func aPublicSnapshotAndItsLastSuccessAreReadBackByTheNextStore() async throws {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            let refreshed = Date(timeIntervalSinceReferenceDate: 800_000_000)
            store.setMenuBar(Self.menu, for: Self.clock)
            store.setSubtitle("Runs: 2", for: Self.logRun)
            store.setLastRefresh(refreshed, of: Self.logRun)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).lastRefresh(of: Self.logRun) != nil }
            let next = ExtensionSnapshotStore(fileURL: fileURL)
            #expect(next.menuBar(for: Self.clock) == Self.menu)
            #expect(next.menuBar(for: Self.clock)?.lastSuccess == Self.lastSuccess)
            #expect(next.subtitle(for: Self.logRun) == "Runs: 2")
            #expect(next.lastRefresh(of: Self.logRun) == refreshed)
        }

        @Test(arguments: [nil, .memoryOnly] as [ExtensionUI.MenuBar.Persistence?])
        func aPrivateSnapshotNeverReachesTheFile(_ persistence: ExtensionUI.MenuBar.Persistence?) async throws
        {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            let privateMenu = ExtensionUI.MenuBar(
                title: "Private meeting", persistence: persistence, lastSuccess: Self.lastSuccess,
                sections: [])
            store.setMenuBar(privateMenu, for: Self.forecast)
            store.setMenuBar(Self.menu, for: Self.clock)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.clock) != nil }
            #expect(store.menuBar(for: Self.forecast) == privateMenu)
            #expect(ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.forecast) == nil)
            #expect(try !String(contentsOf: fileURL, encoding: .utf8).contains("Private meeting"))
        }

        @Test func aLoadingRefreshKeepsTheLastSuccessfulSnapshot() {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            store.setMenuBar(Self.menu, for: Self.clock)
            let loading = ExtensionUI.MenuBar(isLoading: true, persistence: .disk, sections: [])
            let visible = store.setMenuBar(loading, for: Self.clock)
            #expect(visible == Self.menu)
            #expect(store.menuBar(for: Self.clock)?.lastSuccess == Self.lastSuccess)
        }

        @Test func switchingToPrivateLoadingRemovesTheOldDiskSnapshot() async throws {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            store.setMenuBar(Self.menu, for: Self.clock)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.clock) != nil }
            let loading = ExtensionUI.MenuBar(title: "New private account", isLoading: true, sections: [])
            let visible = store.setMenuBar(loading, for: Self.clock)
            #expect(visible == loading)
            #expect(store.menuBar(for: Self.clock) == nil)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.clock) == nil }
            #expect(try !String(contentsOf: fileURL, encoding: .utf8).contains("New private account"))
        }

        @Test func loadingAnOldFileRemovesUnclassifiedSnapshotsAndKeepsSubtitles() async throws {
            let legacy = """
                {"menuBars":{"hello/clock":{"title":"Legacy private title","isLoading":false,"isHidden":false,
                "sections":[]}},"subtitles":{"hello/log-run":"Runs: 2"},"refreshes":{}}
                """
            try Data(legacy.utf8).write(to: fileURL)
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            #expect(store.menuBar(for: Self.clock) == nil)
            try await until {
                try !String(contentsOf: fileURL, encoding: .utf8).contains("Legacy private title")
            }
            #expect(ExtensionSnapshotStore(fileURL: fileURL).subtitle(for: Self.logRun) == "Runs: 2")
        }

        @Test func invalidatingAnAccountClearsItsPublicAndPrivateSnapshots() async throws {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            store.setMenuBar(Self.menu, for: Self.clock)
            store.setMenuBar(.init(title: "Private meeting", sections: []), for: Self.logRun)
            store.setMenuBar(Self.menu, for: Self.forecast)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.forecast) != nil }
            store.invalidateMenuBars(for: Self.clock.extensionID)
            #expect(store.menuBar(for: Self.clock) == nil)
            #expect(store.menuBar(for: Self.logRun) == nil)
            try await until { ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.clock) == nil }
            #expect(ExtensionSnapshotStore(fileURL: fileURL).menuBar(for: Self.forecast) == Self.menu)
        }

        @Test func aClearedSubtitleIsGone() {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            store.setSubtitle("Runs: 2", for: Self.logRun)
            store.setSubtitle(nil, for: Self.logRun)
            #expect(store.subtitle(for: Self.logRun) == nil)
        }

        @Test func removingAnExtensionKeepsTheOthers() async throws {
            let store = ExtensionSnapshotStore(fileURL: fileURL)
            store.setMenuBar(Self.menu, for: Self.clock)
            store.setSubtitle("Runs: 2", for: Self.logRun)
            store.setSubtitle("12°", for: Self.forecast)
            store.remove(extensionID: "hello")
            #expect(store.menuBar(for: Self.clock) == nil)
            #expect(store.subtitle(for: Self.logRun) == nil)
            #expect(store.subtitle(for: Self.forecast) == "12°")
            try await until {
                let next = ExtensionSnapshotStore(fileURL: fileURL)
                return next.menuBar(for: Self.clock) == nil && next.subtitle(for: Self.forecast) == "12°"
            }
        }

        private func until(_ condition: () throws -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while try !condition(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            try #require(try condition())
        }
    }
}
