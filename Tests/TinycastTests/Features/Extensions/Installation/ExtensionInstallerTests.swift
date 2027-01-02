import CryptoKit
import Foundation
import Observation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Installation {
    @MainActor
    @Suite("Store installer", .timeLimit(.minutes(1)))
    struct ExtensionInstallerTests {
        @MainActor
        private final class Store {
            let scratch: ScratchDirectory
            let records: InstalledExtensionStore
            var folder: URL { scratch.url.appending(path: "Extensions", directoryHint: .isDirectory) }
            var bundles: [String: ExtensionBundle] = [:]
            var active: ExtensionSession?
            var index: ExtensionIndex?
            var automatic = true
            var archive = Data()
            var downloads = 0
            var reports: [URLRequest] = []
            let reported = AsyncStream<Void>.makeStream()
            var gate: ControlledWaits?
            var offline = false
            var acceptSignature = true
            var extensionsEnabled = true
            var invalidated: [String] = []
            var uninstalled: [String] = []

            init() throws {
                scratch = try ScratchDirectory("installer")
                records = InstalledExtensionStore(
                    fileURL: scratch.url.appending(path: "records.json"),
                    keychain: KeychainSecretStore(scope: UUID().uuidString))
            }

            lazy var installer = ExtensionInstaller(
                folder: folder, installed: records, index: { [unowned self] in index },
                bundles: { [unowned self] in bundles }, automatic: { [unowned self] in automatic },
                activeSession: { [unowned self] _ in active },
                publish: { [unowned self] in bundles[$0.id] = $0 },
                fetch: { [weak self] request, limit, progress in
                    guard let self else { throw CancellationError() }
                    await progress?(0.5)
                    return try await respond(request, limit: limit)
                },
                verify: { [acceptSignature] _, _ in
                    if !acceptSignature { throw ExtensionSignatureService.Failure.noTeamID }
                })

            private func respond(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
                let url = try #require(request.url)
                if request.httpMethod == "POST" {
                    #expect(url.absoluteString == "https://tinycast.dev/api/v1/extensions/test/installs")
                    #expect(request.httpBody == nil)
                    #expect(bundles["test"] != nil)
                    reports.append(request)
                    reported.continuation.yield()
                    throw URLError(.timedOut)
                }
                downloads += 1
                let bytes = archive
                #expect(url.host == "extensions.tinycast.dev")
                if let gate { try? await gate.suspend(for: .zero) }
                if offline { throw URLError(.notConnectedToInternet) }
                let response = try #require(
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (bytes, response)
            }

            func offer(
                _ version: String, api: ExtensionAPIVersion = .current, link: Bool = false
            ) async throws -> ExtensionIndexFile.Entry {
                let manifest = ExtensionManifest(
                    api: api, id: "test", name: "Test", version: version, description: "Test package",
                    author: .init(name: "Test", github: "test"), categories: ["test"],
                    icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
                    commands: [.init(name: "run", title: "Run", mode: .noView)])
                let build = scratch.url.appending(path: UUID().uuidString)
                let source = build.appending(path: "test.tcext")
                let contents = source.appending(path: "Contents")
                let files = FileManager.default
                for part in ["Resources", "MacOS"] {
                    try files.createDirectory(
                        at: contents.appending(path: part), withIntermediateDirectories: true)
                }
                try JSONEncoder().encode(manifest).write(
                    to: contents.appending(path: "Resources/extension.json"))
                let info = [
                    "CFBundleExecutable": "test", "CFBundleShortVersionString": version,
                    "CFBundleIdentifier": ExtensionSignatureService.identifierPrefix + "test"
                ]
                try PropertyListEncoder().encode(info).write(to: contents.appending(path: "Info.plist"))
                try Data("executable".utf8).write(to: contents.appending(path: "MacOS/test"))
                if link {
                    try files.createSymbolicLink(
                        at: contents.appending(path: "Resources/link"), withDestinationURL: scratch.url)
                }
                let output = build.appending(path: "test.zip")
                let result = await CommandProbe.run(
                    executable: URL(filePath: "/usr/bin/ditto"),
                    arguments: ["-c", "-k", "--keepParent", source.path, output.path])
                try #require(result.status == 0)
                archive = try Data(contentsOf: output)
                return list(version, api: api)
            }

            @discardableResult
            func list(
                _ version: String, api: ExtensionAPIVersion = .current, path: String? = nil,
                revoked: [String] = [], hidden: Bool = false
            ) -> ExtensionIndexFile.Entry {
                let digest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
                let entry = ExtensionIndexFile.Entry(
                    id: "test", name: "Test", version: version, firstPublishedAt: "", versionPublishedAt: "",
                    api: api, description: "Test package", author: .init(name: "Test", github: "test"),
                    categories: ["test"], permissions: [],
                    commands: [.init(name: "run", title: "Run", mode: .noView)],
                    archive: .init(
                        path: path ?? "packages/test/\(version)/test.zip", sha256: digest, size: archive.count
                    ),
                    icon: .init(symbol: "star.fill", tint: .blue),
                    iconMedia: .init(light: "", dark: "", glyph: ""),
                    screenshots: [], readme: "", changelog: "")
                index = ExtensionIndex(
                    .init(
                        revision: 1, featured: [], extensions: [entry], unlisted: hidden ? [entry.id] : [],
                        revoked: [.init(id: entry.id, versions: revoked)]), host: .current)
                return entry
            }

            func start(_ entry: ExtensionIndexFile.Entry) -> Bool {
                installer.install(id: entry.id, version: entry.version, sha256: entry.archive.sha256)
            }

            func result() async -> ExtensionInstallation? {
                for await state in Observations({ self.installer.states["test"] }) {
                    switch state {
                    case .queued, .downloading, .verifying, .waitingForExit: continue
                    default: return state
                    }
                }
                return nil
            }

            func installFirst() async throws -> ExtensionBundle {
                let entry = try await offer("1.0.0")
                try #require(start(entry))
                try #require(await result() == .installed(version: entry.version))
                var iterator = reported.stream.makeAsyncIterator()
                _ = await iterator.next()
                return try #require(bundles["test"])
            }

            func rediscover() -> [ExtensionBundle] {
                ExtensionBundle.available(developerMode: false, store: folder)
            }

            func syncSource(
                isRequested: @escaping (String) -> Bool = { _ in true }
            ) -> InstalledExtensionSyncSource {
                InstalledExtensionSyncSource(
                    store: records, installer: installer,
                    bundles: { [unowned self] in extensionsEnabled ? bundles : nil },
                    index: { [unowned self] in index }, isRequested: isRequested,
                    preferencesChanged: { [unowned self] in invalidated.append($0) },
                    uninstall: { [unowned self] id in
                        uninstalled.append(id)
                        bundles[id] = nil
                        return true
                    })
            }
        }

        @Test func syncedInstallWaitsForConsentAndACompatibleHost() async throws {
            let store = try Store()
            store.extensionsEnabled = false
            store.automatic = false
            let api = ExtensionAPIVersion(major: 1, minor: 1)
            let offer = try await store.offer("2.0.0", api: api)
            let state = CloudSyncStateStore(directory: store.scratch.url)
            defer { state.flush() }
            let source = store.syncSource()
            let session = CloudSyncSession(
                store: state, sources: [source], isEnabled: { _ in true }, onEvent: { _ in })
            let name = source.id.recordName(for: offer.id)
            let payload = try #require(SyncPayload.encode(ExtensionRecord(isPinned: true)))
            let record = try CloudSyncRecordCodec.record(
                named: name, systemFields: nil, key: offer.id, payload: payload, modifiedAt: .now,
                assetDirectory: store.scratch.url)
            await session.receive([record], deletions: [])
            #expect(await source.snapshot() == nil)
            #expect(state.state.waitingCategories == [.installedExtensions])
            #expect(store.installer.states.isEmpty)

            store.extensionsEnabled = true
            await session.receive([record], deletions: [])
            #expect(state.deferredArrivals(of: source.id)[name]?.payload == payload)
            #expect(store.installer.states.isEmpty)
            #expect(store.records.records.isEmpty)

            let catalog = try #require(store.index?.file)
            store.index = ExtensionIndex(catalog, host: api)
            await session.receive([record], deletions: [])
            try #require(await store.result() == .installed(version: offer.version))
            await session.receive([record], deletions: [])
            #expect(store.records.record(for: offer.id).isPinned)
            #expect(store.downloads == 1)
            #expect(state.state.deferred.isEmpty)
            #expect(state.state.ledger.pendingChanges.isEmpty)

            store.extensionsEnabled = false
            await session.receive([], deletions: [name])
            #expect(state.state.deferred[name]?.isDeletion == true)
            #expect(store.uninstalled.isEmpty)
            store.extensionsEnabled = true
            #expect(await source.apply(SyncChanges(deletions: [offer.id])).isEmpty)
            #expect(store.uninstalled == [offer.id])
        }

        @Test func deletedArrivalCannotFinishInstalling() async throws {
            let store = try Store()
            let entry = try await store.offer("1.0.0")
            let gate = ControlledWaits()
            store.gate = gate
            let state = CloudSyncStateStore(directory: store.scratch.url)
            defer { state.flush() }
            let name = SyncSourceID.installedExtensions.recordName(for: entry.id)
            let source = store.syncSource { _ in state.state.ledger.entry(named: name) != nil }
            let session = CloudSyncSession(
                store: state, sources: [source], isEnabled: { _ in true }, onEvent: { _ in })
            let record = try CloudSyncRecordCodec.record(
                named: name, systemFields: nil, key: entry.id,
                payload: #require(SyncPayload.encode(ExtensionRecord())), modifiedAt: .now,
                assetDirectory: store.scratch.url)
            await session.receive([record], deletions: [])
            let download = try await gate.next()
            await session.receive([], deletions: [name])
            download.release()
            #expect(await store.result() == .cancelled)
            #expect(store.rediscover().isEmpty)
            #expect(store.reports.isEmpty)
            #expect(state.state.deferred.isEmpty)
        }

        @Test func syncIncludesOnlyPortableSettingsAndKeepsAWorkingCopy() async throws {
            let store = try Store()
            let manifest = ExtensionManifest(
                api: .current, id: "test", name: "Test", version: "1.0.0", description: "",
                author: .init(name: "Test", github: "test"), categories: [],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [],
                preferences: [
                    .init(name: "unit", title: "Unit", kind: .dropdown(options: ["F", "C"])),
                    .init(name: "key", title: "Key", kind: .secret),
                    .init(name: "path", title: "Path", kind: .folder)
                ],
                commands: [
                    .init(
                        name: "now", title: "Now", mode: .menuBar, interval: .minimum,
                        preferences: [.init(name: "show", title: "Show", kind: .checkbox)])
                ])
            let id = manifest.id
            let working = ExtensionBundle(
                url: store.folder, location: store.folder, manifest: manifest, origin: .store, iconStamp: 0)
            store.bundles[id] = working
            store.list("2.0.0", api: .init(major: 1, minor: 1))
            let source = store.syncSource()
            var record = ExtensionRecord(
                preferences: ["unit": .text("C"), "now/show": .bool(true), "key": .text("hidden")],
                isPinned: true, menuBarCommands: ["now"], backgroundRefresh: ["now": false])
            record.isEnabled = false
            let bookmark = try await ExtensionFileBookmark.create(for: store.scratch.url, kind: .folder)
            record[file: "path"] = .init(title: "Local folder", bookmark: bookmark)
            try store.records.save(record, for: id)
            let bytes = try #require(await source.payload(for: id))
            let json = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            #expect(Set(json.keys) == ["isPinned", "preferences", "menuBarCommands", "backgroundRefresh"])
            let preferences = try #require(json["preferences"] as? [String: Any])
            #expect(Set(preferences.keys) == ["unit", "now/show"])

            var local = ExtensionRecord()
            local[file: "path"] = record[file: "path"]
            try store.records.save(local, for: id)
            let arrival = SyncChanges(upserts: [id: bytes])
            #expect(await source.apply(arrival).isEmpty)
            record.isEnabled = true
            record.preferences["key"] = nil
            #expect(store.records.record(for: id) == record)
            #expect(store.invalidated == [id])
            #expect(store.bundles[id] == working)
            #expect(store.installer.states.isEmpty)

            #if DEBUG
                store.bundles[id] = ExtensionBundle(
                    url: store.folder, location: store.folder, manifest: manifest, origin: .developer,
                    iconStamp: 0)
                #expect(await source.snapshot() == [:])
                #expect(await source.payload(for: id) == nil)
                #expect(await source.apply(arrival) == [id])
                #expect(await source.apply(SyncChanges(deletions: [id])).isEmpty)
                #expect(store.uninstalled.isEmpty)
            #endif
        }

        @Test func twoViewsAndSettingsReconnectShareTheFirstInstall() async throws {
            let store = try Store()
            let entry = try await store.offer("1.0.0")
            let gate = ControlledWaits()
            store.gate = gate
            try #require(store.start(entry))
            let download = try await gate.next()
            let call = ExtensionCall.install(
                id: entry.id, version: entry.version, sha256: entry.archive.sha256)
            let wire = try JSONEncoder().encode(call)
            guard
                case .install(let id, let version, let sha) = try JSONDecoder().decode(
                    ExtensionCall.self, from: wire)
            else {
                Issue.record("Lost the install request")
                return
            }
            #expect(store.installer.install(id: id, version: version, sha256: sha))
            let status = MainAppStatus(extensionInstallations: store.installer.states)
            let reconnected = try JSONDecoder().decode(MainAppStatus.self, from: JSONEncoder().encode(status))
            #expect(reconnected.extensionInstallations[id] == .downloading(fraction: 0.5))
            #expect(store.reports.isEmpty)
            download.release()
            try #require(await store.result() == .installed(version: version))
            var iterator = store.reported.stream.makeAsyncIterator()
            _ = await iterator.next()
            #expect(!store.start(entry))
            #expect(store.downloads == 1)
            #expect(store.reports.count == 1)
            let installed = try #require(store.bundles[id])
            #expect(store.rediscover() == [installed])
            #expect(await installed.isCurrent())
        }

        @Test func manualUpdatesPinsAndSkippedReleasesKeepSettingsAcrossRelaunch() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            var record = store.records.record(for: old.id)
            record[text: "unit"] = "C"
            try store.records.save(record, for: old.id)
            store.automatic = false
            let next = try await store.offer("1.3.0")
            store.installer.updateAll(automatically: true)
            #expect(store.downloads == 1)
            #expect(store.installer.states[old.id] == .installed(version: "1.0.0"))
            try store.installer.setPinned(true, for: old.id)
            store.automatic = true
            store.installer.updateAll(automatically: true)
            store.installer.updateAll(automatically: false)
            #expect(store.installer.states[old.id] == .installed(version: "1.0.0"))
            try #require(store.start(next))
            #expect(await store.result() == .installed(version: "1.3.0"))
            let restarted = InstalledExtensionStore(
                fileURL: store.scratch.url.appending(path: "records.json"),
                keychain: KeychainSecretStore(scope: UUID().uuidString))
            #expect(restarted.record(for: old.id)[text: "unit"] == "C")
            #expect(restarted.record(for: old.id).isPinned)
            #expect(store.rediscover().first?.manifest.version == "1.3.0")
            #expect(!store.start(next))
            #expect(store.reports.count == 1)
            #expect(store.downloads == 2)
        }

        @Test func backgroundUpdateWaitsForTheWorkerAndRechecksThePin() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            let next = try await store.offer("2.0.0")
            let session = ExtensionSession(
                extensionID: old.id, executable: old.executableURL,
                start: .init(
                    api: .current, command: "run", reason: .user, preferences: [:],
                    dataFolder: store.scratch.url, locale: "en", appearance: .dark),
                perform: { _ in .reply(.success(nil)) })
            store.active = session
            store.installer.updateAll(automatically: true)
            for await state in Observations({ store.installer.states[old.id] }) {
                if state == .waitingForExit { break }
                if case .failed = state {
                    Issue.record("The update failed before the worker exited")
                    return
                }
            }
            #expect(store.rediscover() == [old])
            try store.installer.setPinned(true, for: old.id)
            store.active = nil
            session.stop(.closed)
            #expect(await store.result() == .cancelled)
            #expect(store.rediscover() == [old])
            try store.installer.setPinned(false, for: old.id)
            #expect(await store.result() == .installed(version: next.version))
            #expect(store.reports.count == 1)
        }

        @Test func cancelledTransferCannotOverwriteARetry() async throws {
            let store = try Store()
            let entry = try await store.offer("1.0.0")
            let gate = ControlledWaits()
            store.gate = gate
            try #require(store.start(entry))
            let first = try await gate.next()
            store.installer.cancel(entry.id)
            #expect(store.installer.states[entry.id] == .cancelled)
            store.gate = nil
            try #require(store.start(entry))
            first.release()
            #expect(await store.result() == .installed(version: entry.version))
            #expect(store.downloads == 2)
        }

        enum Change: CaseIterable { case revoke, hide, replace, disable, uninstall, stopUpdates }

        @Test(arguments: Change.allCases)
        func changesDuringTransferInvalidateTheOffer(_ change: Change) async throws {
            let store = try Store()
            let old = try await store.installFirst()
            let next = try await store.offer("1.1.0")
            let gate = ControlledWaits()
            store.gate = gate
            store.installer.updateAll(automatically: true)
            let transfer = try await gate.next()
            switch change {
            case .revoke: store.list(next.version, revoked: [next.version])
            case .hide: store.list(next.version, hidden: true)
            case .replace:
                store.archive.append(1)
                store.list(next.version)
            case .disable:
                store.index = nil
                store.installer.stop()
            case .uninstall:
                store.installer.beginRemoval(old.id)
                try FileManager.default.removeItem(at: old.url)
                store.bundles[old.id] = nil
                store.installer.endRemoval(old.id)
            case .stopUpdates: store.automatic = false
            }
            transfer.release()
            let result = await store.result()
            #expect(result == (change == .uninstall ? nil : .cancelled))
            #expect(store.rediscover() == (change == .uninstall ? [] : [old]))
            #expect(store.reports.count == 1)
        }

        enum Invalid: CaseIterable {
            case digest, size, link, version, api, signature, path, oversized, corrupt
        }

        @Test(arguments: Invalid.allCases)
        func invalidPackagesNeverReachTheStore(_ invalid: Invalid) async throws {
            let store = try Store()
            var entry = try await store.offer("1.0.0", link: invalid == .link)
            switch invalid {
            case .digest: store.archive[0] ^= 1
            case .size: store.archive.removeLast()
            case .link: break
            case .version: entry = store.list("2.0.0")
            case .api:
                _ = try await store.offer("1.0.0", api: .init(major: 1, minor: 1))
                entry = store.list("1.0.0")
            case .signature: store.acceptSignature = false
            case .path: entry = store.list("1.0.0", path: "https://example.org/test.zip")
            case .oversized:
                let end = store.archive.count - 22
                let central = store.archive.withUnsafeBytes {
                    Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: end + 16, as: UInt32.self)))
                }
                store.archive[central + 27] = 255
                entry = store.list("1.0.0")
            case .corrupt:
                store.archive.removeLast(20)
                entry = store.list("1.0.0")
            }
            try #require(store.start(entry))
            let failure = await store.result()
            #expect(failure == .failed(invalid == .signature ? .invalidSignature : .invalidPackage))
            #expect(store.rediscover().isEmpty)
            #expect(store.reports.isEmpty)
            if invalid == .path { #expect(store.downloads == 0) }
        }

        @Test func incompatibleOrRevokedOffersCannotReplaceAWorkingCopy() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            for api in [ExtensionAPIVersion(major: 0, minor: 9), .init(major: 1, minor: 1)] {
                let next = store.list("2.0.0", api: api)
                #expect(!store.start(next))
                store.installer.updateAll(automatically: false)
            }
            let revoked = store.list("2.0.0", revoked: [old.manifest.version])
            #expect(!store.start(revoked))
            #expect(store.rediscover() == [old])
            #expect(store.downloads == 1)
        }

        @Test func offlineAndFailedStagingPreserveOldFilesUntilUpdateAllRetries() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            store.automatic = false
            let next = try await store.offer("1.1.0")
            store.offline = true
            store.installer.updateAll(automatically: false)
            #expect(await store.result() == .failed(.download))
            #expect(store.rediscover() == [old])
            store.offline = false
            let good = store.archive
            store.archive.removeLast()
            store.list(next.version)
            store.installer.updateAll(automatically: false)
            #expect(await store.result() == .failed(.invalidPackage))
            #expect(store.rediscover() == [old])
            store.archive = good
            store.list(next.version)
            store.installer.updateAll(automatically: false)
            #expect(await store.result() == .installed(version: next.version))
            #expect(store.rediscover().first?.manifest.version == next.version)
            #expect(store.reports.count == 1)
        }

        @Test func updateRejectsAReplacedBundleAndRetriesWithTheOriginal() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            let next = try await store.offer("1.1.0")
            let gate = ControlledWaits()
            store.gate = gate
            try #require(store.start(next))
            let download = try await gate.next()
            let files = FileManager.default
            #expect(store.records.record(for: old.id).lastUpdatedAt == nil)
            let backup = store.scratch.url.appending(path: "test.tcext")
            try files.moveItem(at: old.url, to: backup)
            try files.createSymbolicLink(at: old.url, withDestinationURL: backup)
            download.release()
            #expect(await store.result() == .failed(.changed))
            #expect(store.rediscover().isEmpty)
            #expect(try ExtensionBundle.load(at: backup, origin: .store).manifest == old.manifest)
            try files.removeItem(at: old.url)
            try files.moveItem(at: backup, to: old.url)
            #expect(store.rediscover() == [old])
            store.gate = nil
            try #require(store.start(next))
            #expect(await store.result() == .installed(version: next.version))
            #expect(store.rediscover().first?.manifest.version == next.version)
            let saved = InstalledExtensionStore(fileURL: store.scratch.url.appending(path: "records.json"))
            #expect(saved.record(for: old.id).lastUpdatedAt != nil)
            #expect(store.reports.count == 1)
        }

        @Test func startupRemovesOnlyAbandonedStagingDirectories() async throws {
            let store = try Store()
            let old = try await store.installFirst()
            let files = FileManager.default
            let stage = store.folder.appending(path: ".install-\(UUID())")
            try files.createDirectory(at: stage, withIntermediateDirectories: false)
            try files.copyItem(at: old.url, to: stage.appending(path: "test.tcext"))
            let unrelated = store.folder.appending(path: ".install-notes")
            try files.createDirectory(at: unrelated, withIntermediateDirectories: false)
            let link = store.folder.appending(path: ".install-\(UUID())")
            try files.createSymbolicLink(at: link, withDestinationURL: old.url)

            #expect(store.rediscover() == [old])
            #expect(files.fileExists(atPath: stage.path))
            ExtensionPackage.discardAbandoned(in: store.folder)
            #expect(!files.fileExists(atPath: stage.path))
            #expect(files.fileExists(atPath: unrelated.path))
            #expect(files.fileExists(atPath: link.path))
            #expect(store.rediscover() == [old])
        }

        @Test func aStoreDirectoryLinkNeverReceivesAStagedPackage() async throws {
            let store = try Store()
            let entry = try await store.offer("1.0.0")
            let elsewhere = store.scratch.url.appending(path: "elsewhere")
            let files = FileManager.default
            try files.createDirectory(at: elsewhere, withIntermediateDirectories: false)
            try files.createSymbolicLink(at: store.folder, withDestinationURL: elsewhere)
            try #require(store.start(entry))
            #expect(await store.result() == .failed(.storage))
            #expect(try files.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
            #expect(store.reports.isEmpty)
        }

        @Test func commitCannotOverwriteAnUnexpectedDestination() async throws {
            let store = try Store()
            let entry = try await store.offer("1.0.0")
            let unexpected = store.folder.appending(path: "test.tcext")
            try FileManager.default.createDirectory(at: unexpected, withIntermediateDirectories: true)
            let existing = unexpected.appending(path: "keep")
            try Data([42]).write(to: existing)
            try #require(store.start(entry))
            #expect(await store.result() == .failed(.storage))
            #expect(try Data(contentsOf: existing) == Data([42]))
            #expect(store.reports.isEmpty)
            try FileManager.default.removeItem(at: unexpected)
            try #require(store.start(entry))
            #expect(await store.result() == .installed(version: entry.version))
            #expect(store.rediscover().count == 1)
        }
    }
}
