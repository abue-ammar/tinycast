import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Installation {
    @MainActor
    @Suite("Installed Extensions")
    final class InstalledExtensionStoreTests {
        private let scratch: ScratchDirectory
        private let keychain = KeychainSecretStore(scope: "InstalledExtensionStoreTests-\(UUID().uuidString)")
        private let record = ExtensionRecord(
            preferences: ["city": .text("Dhaka"), "short": .bool(true)], isPinned: true,
            menuBarCommands: ["clock"], backgroundRefresh: ["sync": true])

        private var fileURL: URL { scratch.url.appending(path: "extensions.json") }

        init() throws {
            scratch = try ScratchDirectory("installed-extensions")
        }

        isolated deinit {
            try? keychain.removeSecret(for: "weather")
        }

        private func makeStore() -> InstalledExtensionStore {
            InstalledExtensionStore(fileURL: fileURL, keychain: keychain)
        }

        private func manifest(
            _ kind: ExtensionManifest.Preference.Kind
        ) -> ExtensionManifest {
            ExtensionManifest(
                id: "weather", name: "Weather", version: "1.0.0", description: "A test extension.",
                author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [],
                preferences: [ExtensionManifest.Preference(name: "key", title: "Key", kind: kind)],
                commands: [ExtensionManifest.Command(name: "run", title: "Run", mode: .view)])
        }

        @Test func anExtensionNeverSavedHasAnEmptyRecord() {
            #expect(makeStore().record(for: "weather") == ExtensionRecord())
        }

        @Test func aSavedRecordIsReadBackByTheNextStore() throws {
            try makeStore().save(record, secrets: [:], for: "weather")
            #expect(makeStore().records == ["weather": record])
        }

        @Test func aSecretGoesToTheKeychainAndNeverToTheFile() throws {
            let store = makeStore()
            try store.save(record, secrets: ["key": "hunter2"], for: "weather")
            #expect(try store.secrets(for: manifest(.secret)) == ["key": "hunter2"])
            #expect(try !String(contentsOf: fileURL, encoding: .utf8).contains("hunter2"))
        }

        @Test func aManifestWithNoSecretReadsNone() throws {
            let store = makeStore()
            try store.save(record, secrets: ["key": "hunter2"], for: "weather")
            #expect(try store.secrets(for: manifest(.text)).isEmpty)
        }

        @Test func aRecordSavedAloneKeepsTheSecret() throws {
            let store = makeStore()
            try store.save(ExtensionRecord(), secrets: ["key": "hunter2"], for: "weather")
            try store.save(record, for: "weather")
            #expect(try store.secrets(for: manifest(.secret)) == ["key": "hunter2"])
            #expect(makeStore().records == ["weather": record])
        }

        @Test func clearingASecretRemovesItsItem() throws {
            let store = makeStore()
            try store.save(record, secrets: ["key": "hunter2"], for: "weather")
            try store.save(record, secrets: ["key": ""], for: "weather")
            #expect(try !keychain.hasSecret(for: "weather"))
        }

        @Test func removingAnExtensionLeavesNothingOfItAndKeepsTheRest() throws {
            let store = makeStore()
            try store.save(record, secrets: ["key": "hunter2"], for: "weather")
            try store.save(record, secrets: [:], for: "notes")
            try store.remove("weather")
            #expect(try !keychain.hasSecret(for: "weather"))
            #expect(makeStore().records == ["notes": record])
        }

        @Test func aRecordThatCannotBeWrittenIsNotKept() {
            let store = InstalledExtensionStore(
                fileURL: scratch.url.appending(path: "missing/extensions.json"), keychain: keychain)
            #expect(throws: (any Error).self) { try store.save(record, secrets: [:], for: "weather") }
            #expect(store.records.isEmpty)
        }
    }
}
