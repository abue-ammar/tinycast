import CryptoKit
import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Installation {
    @Suite("Signed Store catalog", .timeLimit(.minutes(1)))
    @MainActor
    struct ExtensionIndexStoreTests {
        @MainActor
        private final class Publisher {
            let directory: ScratchDirectory
            let key = Curve25519.Signing.PrivateKey()
            var file: URL { directory.url.appending(path: "catalog.plist") }
            var bytes = Data()
            var signature = Data()
            var status = 200
            var proofStatus = 200
            var stats = Data()
            var requests: [URLRequest] = []
            var checks: [Bool] = []
            var gate: ControlledWaits?

            init() throws {
                directory = try ScratchDirectory()
                try publish(1)
            }

            func publish(
                _ revision: UInt64, hidden: Bool = false, revoked: Bool = false,
                entries: [ExtensionIndexFile.Entry] = []
            ) throws {
                let index = ExtensionIndexFile(
                    revision: revision, featured: [], extensions: entries, unlisted: hidden ? ["notes"] : [],
                    revoked: revoked ? [.init(id: "notes", versions: ["1.0.0"])] : [])
                bytes = try JSONEncoder().encode(index)
                signature = try key.signature(for: bytes)
            }

            func makeStore(
                cache: URL? = nil,
                wait: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
            ) -> ExtensionIndexStore {
                ExtensionIndexStore(
                    fileURL: cache ?? file, publicKey: key.publicKey.rawRepresentation.base64EncodedString(),
                    fetch: { request, _ in try await self.respond(to: request) }, wait: wait,
                    checked: { self.checks.append($0) })
            }

            private func respond(to request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                requests.append(request)
                let url = try #require(request.url)
                if url.absoluteString == "https://tinycast.dev/api/v1/extensions/stats" {
                    return (
                        stats,
                        try #require(
                            HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                    )
                }
                let catalog = url.lastPathComponent == "index.json"
                let code = catalog ? status : proofStatus
                if catalog {
                    #expect(url.absoluteString == "https://extensions.tinycast.dev/v1/index.json")
                } else {
                    let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                    #expect(
                        url.absoluteString == "https://extensions.tinycast.dev/v1/signatures/\(digest).sig")
                    #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
                    // Simulate a completed transport delivering bytes after cancellation.
                    if let gate { try? await gate.suspend(for: .zero) }
                }
                let response = try #require(
                    HTTPURLResponse(
                        url: url, statusCode: code, httpVersion: nil, headerFields: ["ETag": "\"tag\""]))
                return (code == 304 ? Data() : (catalog ? bytes : signature), response)
            }
        }

        private let publisher: Publisher

        init() throws { publisher = try Publisher() }

        @Test func conditionalRefreshAndSettingsReuseVerifiedBytes() async throws {
            let main = publisher.makeStore()
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            #expect(await main.refresh()?.value == true)
            #expect(main.index?.file.revision == 1)
            #expect(publisher.requests.count == 2)
            publisher.status = 304
            #expect(await main.refresh()?.value == true)
            #expect(publisher.requests.count == 3)
            #expect(publisher.checks == [true, false])
            #expect(publisher.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"tag\"")
            let settings = publisher.makeStore()
            settings.readCache()
            await settings.waitForCache()
            #expect(settings.index?.file == main.index?.file)
            #expect(settings.refresh() == nil)
            #expect(publisher.requests.count == 3)
        }

        @Test func browsingKeepsStaleCountsOnFailureAndIgnoresUnknownIDs() async throws {
            let main = publisher.makeStore()
            try publisher.publish(1, entries: [StoreFixture.entry("notes"), StoreFixture.entry("clock")])
            #expect(main.refreshStore() == nil)
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            publisher.stats = Data(
                #"{"asOf":"2026-01-01T00:00:00.000Z","counts":{"notes":3,"clock":-1,"unknown":80}}"#.utf8)
            let first = main.refreshStore()
            #expect(first == main.refreshStore())
            #expect(main.refreshStatus.isChecking)
            await first?.value
            #expect(main.refreshStatus.checkedAt != nil)
            #expect(main.counts == ["notes": 3])
            publisher.stats = Data()
            publisher.status = 503
            await main.refreshStore()?.value
            #expect(main.refreshStatus.failed)
            #expect(main.counts == ["notes": 3])
            publisher.status = 304
            let now = Date().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            publisher.stats = Data(#"{"asOf":"\#(now)","counts":{"notes":8}}"#.utf8)
            await main.refreshStore()?.value
            #expect(!main.refreshStatus.failed)
            #expect(main.counts == ["notes": 8])
            #expect(main.refreshStore() == nil)
            #expect(await main.refresh()?.value == true)
            #expect(publisher.requests.filter { $0.url?.lastPathComponent == "stats" }.count == 3)
        }

        @Test func aDailyCheckJoinsAManualRefresh() async throws {
            let waits = ControlledWaits()
            let main = publisher.makeStore(wait: waits.suspend)
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            let tomorrow = try await waits.next()
            #expect(tomorrow.duration == .seconds(86400))
            #expect(publisher.requests.count == 2)
            let gate = ControlledWaits()
            publisher.gate = gate
            try publisher.publish(2)
            tomorrow.release()
            let proof = try await gate.next()
            let manual = try #require(main.refresh())
            proof.release()
            #expect(await manual.value)
            #expect(publisher.requests.count == 4)
            #expect(main.index?.file.revision == 2)
        }

        @Test func a304KeepsTheCatalogFreshAcrossReenablingAndRestarting() async throws {
            let seed = publisher.makeStore()
            seed.setEnabled(true)
            #expect(await seed.refresh()?.value == true)
            seed.setEnabled(false)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -90000)], ofItemAtPath: publisher.file.path)
            publisher.status = 304

            let waits = ControlledWaits()
            let store = publisher.makeStore(wait: waits.suspend)
            store.setEnabled(true)
            _ = try await waits.next()
            #expect(publisher.requests.count == 3)
            store.setEnabled(false)
            store.setEnabled(true)
            _ = try await waits.next()
            #expect(publisher.requests.count == 3)
            store.setEnabled(false)

            let restarted = publisher.makeStore(wait: waits.suspend)
            restarted.setEnabled(true)
            defer { restarted.setEnabled(false) }
            _ = try await waits.next()
            #expect(restarted.index?.file.revision == 1)
            #expect(publisher.requests.count == 3)
        }

        @Test func aFailedCacheWriteEnforcesRevocationsAndRetriesWithoutAnETag() async throws {
            let folder = publisher.directory.url.appending(path: "missing")
            let file = folder.appending(path: "index.plist")
            let main = publisher.makeStore(cache: file)
            try publisher.publish(1, revoked: true)
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            #expect(await main.refresh()?.value == true)
            #expect(main.index?.isRevoked("notes", version: "1.0.0") == true)
            #expect(main.cachedRevision == nil)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(await main.refresh()?.value == true)
            #expect(main.cachedRevision == 1)
            #expect(publisher.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })
            let settings = publisher.makeStore(cache: file)
            settings.readCache()
            await settings.waitForCache()
            #expect(settings.index?.isRevoked("notes", version: "1.0.0") == true)
        }

        @Test func badSignaturesAndMissingLocalBytesCannotAuthorizeA304() async throws {
            let store = publisher.makeStore()
            publisher.signature[0] ^= 1
            store.setEnabled(true)
            defer { store.setEnabled(false) }
            #expect(await store.refresh()?.value == false)
            #expect(store.index == nil)
            #expect(!FileManager.default.fileExists(atPath: publisher.file.path))
            try publisher.publish(1)
            #expect(await store.refresh()?.value == true)
            store.setEnabled(false)
            let disk = try Data(contentsOf: publisher.file)
            let object = try PropertyListSerialization.propertyList(from: disk, format: nil)
            var cache = try #require(object as? [String: Any])
            cache["signature"] = Data(repeating: 0, count: 64)
            try PropertyListSerialization.data(fromPropertyList: cache, format: .binary, options: 0)
                .write(to: publisher.file)
            let restarted = publisher.makeStore()
            publisher.status = 304
            restarted.setEnabled(true)
            defer { restarted.setEnabled(false) }
            #expect(await restarted.refresh()?.value == false)
            #expect(restarted.index == nil)
            #expect(publisher.requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil)
        }

        @Test func interruptedOrStaleRefreshLeavesTheLastGoodRevisionIntact() async throws {
            let main = publisher.makeStore()
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            try publisher.publish(3, hidden: true)
            #expect(await main.refresh()?.value == true)
            let original = try Data(contentsOf: publisher.file)
            try publisher.publish(4)
            publisher.proofStatus = 404
            #expect(await main.refresh()?.value == false)
            publisher.proofStatus = 200
            publisher.bytes.append(32)
            #expect(await main.refresh()?.value == false)
            for revision: UInt64 in [1, 3] {
                try publisher.publish(revision)
                #expect(await main.refresh()?.value == false)
            }
            #expect(try Data(contentsOf: publisher.file) == original)
            #expect(main.index?.file.unlisted == ["notes"])
            try publisher.publish(4)
            #expect(await main.refresh()?.value == true)
            #expect(main.index?.file.unlisted == [])
            #expect(main.index?.file.revision == 4)
        }

        @Test func aSkippedFutureListingStillRevokesWhileHiddenAndAfterRestart() async throws {
            let main = publisher.makeStore()
            main.setEnabled(true)
            defer { main.setEnabled(false) }
            try publisher.publish(1, hidden: true)
            #expect(await main.refresh()?.value == true)
            let installed = ExtensionIndex.Installed(
                id: "notes", version: "1.0.0", api: .current, isPinned: true)
            #expect(main.index?.status(of: installed) == .unlisted)
            let json = """
                {"revision":2,"extensions":[{"id":"future","mode":"future-mode"}],"featured":[],
                "unlisted":["notes"],"revoked":[{"id":"notes","versions":["1.0.0"]}]}
                """
            publisher.bytes = Data(json.utf8)
            publisher.signature = try publisher.key.signature(for: publisher.bytes)
            #expect(await main.refresh()?.value == true)
            #expect(main.index?.file.extensions.isEmpty == true)
            #expect(main.index?.status(of: installed) == .revoked)
            main.setEnabled(false)
            let restarted = publisher.makeStore()
            restarted.setEnabled(true)
            defer { restarted.setEnabled(false) }
            await restarted.waitForCache()
            #expect(restarted.index?.status(of: installed) == .revoked)
            publisher.status = 503
            #expect(await restarted.refresh()?.value == false)
            publisher.status = 200
            try publisher.publish(3)
            #expect(await restarted.refresh()?.value == false)
            #expect(restarted.index?.status(of: installed) == .revoked)
            try publisher.publish(4, revoked: true)
            #expect(await restarted.refresh()?.value == true)
            #expect(restarted.index?.status(of: installed) == .revoked)
        }

        @Test func overlappingChecksShareOneRequestAndOffDiscardsALateSignature() async throws {
            let gate = ControlledWaits()
            publisher.gate = gate
            let store = publisher.makeStore()
            store.setEnabled(true)
            defer { store.setEnabled(false) }
            let first = try #require(store.refresh())
            let waiting = try await gate.next()
            let second = try #require(store.refresh())
            #expect(first == second)
            #expect(publisher.requests.count == 2)
            store.setEnabled(false)
            waiting.release()
            #expect(await first.value == false)
            #expect(store.index == nil)
            #expect(store.refresh() == nil)
            #expect(!FileManager.default.fileExists(atPath: publisher.file.path))
            publisher.gate = nil
            try publisher.publish(2)
            store.setEnabled(true)
            #expect(await store.refresh()?.value == true)
            #expect(store.index?.file.revision == 2)
        }
    }
}
