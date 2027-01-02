import CryptoKit
import SwiftUI
import Testing

@testable import Tinycast

enum StoreFixture {
    static func entry(
        _ id: String, name: String? = nil, author: String = "alex", added: String = "2026-11-01",
        updated: String? = nil, api: ExtensionAPIVersion = .current
    ) -> ExtensionIndexFile.Entry {
        ExtensionIndexFile.Entry(
            id: id, name: name ?? id, version: "2.0.0", firstPublishedAt: added,
            versionPublishedAt: updated ?? added, api: api, description: "Keeps your Mac awake.",
            author: .init(name: author.capitalized, github: author), categories: ["utilities", id],
            permissions: [.powerAssertions],
            commands: [
                .init(name: "inspect", title: "Show Sleep Blockers", mode: .view, keywords: ["caffeine"])
            ],
            archive: .init(path: "", sha256: "", size: 1), icon: .init(symbol: "star.fill", tint: .blue),
            iconMedia: .init(light: "", dark: "", glyph: ""), screenshots: [],
            readme: "", changelog: "")
    }

    static func index(_ entries: [ExtensionIndexFile.Entry], featured: [String] = []) -> ExtensionIndex {
        ExtensionIndex(
            .init(revision: 1, featured: featured, extensions: entries, revoked: []), host: .current)
    }
}

extension ExtensionsSuite.Installation {
    @Suite("Store discovery and details")
    @MainActor
    struct ExtensionStoreTests {
        private let catalog = StoreFixture.index(
            [
                StoreFixture.entry("notes", name: "Alpha", updated: "2026-12-01"),
                StoreFixture.entry("clock", name: "Alpha", updated: "2026-12-21"),
                StoreFixture.entry("beta", author: "mira", added: "2026-12-21")
            ], featured: ["beta", "missing", "notes"])

        @Test func discoverySharesOneDeterministicOrderPerSort() {
            var search = ExtensionStoreSearch()
            func groups(_ counts: [String: Int] = [:]) -> [[String]] {
                search.sections(in: catalog, counts: counts).map { $0.entries.map(\.id) }
            }
            #expect(groups() == [["beta", "notes"], ["clock"]])
            search.order = .featured
            #expect(groups() == [["beta", "notes"]])
            search.category = "notes"
            #expect(groups() == [["notes"]])
            search.query = "Mira"
            #expect(groups().isEmpty)
            search = ExtensionStoreSearch()
            search.order = .recentlyAdded
            #expect(groups() == [["beta", "clock", "notes"]])
            search.order = .recentlyUpdated
            #expect(groups() == [["clock", "notes"]])
            search.order = .popular
            #expect(groups() == [["beta", "notes"], ["clock"]])
            #expect(groups(["notes": 3, "clock": 3, "unknown": 99]) == [["clock", "notes", "beta"]])
            search.order = .name
            search.query = " alpha "
            #expect(groups() == [["clock", "notes"]])
            search.query = "sleep"
            #expect(search.matchedCommand(in: StoreFixture.entry("sleep")) == nil)
            search.query = "Mira"
            #expect(groups() == [["beta"]])
            search.query = "@alex"
            #expect(groups() == [["clock", "notes"]])
            search.category = "clock"
            #expect(groups() == [["clock"]])
            search.author = "mira"
            #expect(groups().isEmpty)
            search.author = "alex"
            for query in ["sleep blockers", "CAFFEINE", "inspect"] {
                search.query = query
                #expect(groups() == [["clock"]])
                #expect(search.matchedCommand(in: StoreFixture.entry("clock")) == "inspect")
            }
        }

        @Test func catalogEntriesWaitForTheInstalledExtensionScan() {
            let entry = StoreFixture.entry("notes")
            let index = StoreFixture.index([entry])
            func listing(ready: Bool) -> ExtensionStoreListing {
                ExtensionStoreListing(
                    id: entry.id, index: index, bundle: nil, record: ExtensionRecord(),
                    installation: nil, ready: ready)
            }
            let pending = listing(ready: false)
            #expect(pending.entry == entry)
            #expect(!pending.canInstall)
            #expect(pending.actionTitle == nil)
            #expect(listing(ready: true).canInstall)
        }

        @Test func installedAndOfferedCopiesAreCheckedIndependently() throws {
            let scratch = try ScratchDirectory()
            let next = StoreFixture.entry("notes")
            let local = ExtensionManifest(
                api: .current, id: next.id, name: next.name, version: "1.0.0", description: next.description,
                author: next.author, categories: next.categories, icon: next.icon,
                permissions: next.permissions, preferences: [], commands: next.commands)
            let bundle = ExtensionBundle(
                url: scratch.url, location: scratch.url, manifest: local, origin: .store, iconStamp: 0)
            func listing(
                _ index: ExtensionIndex?, _ state: ExtensionInstallation? = nil
            ) -> ExtensionStoreListing {
                ExtensionStoreListing(
                    id: next.id, index: index, bundle: bundle,
                    record: ExtensionRecord(isPinned: true), installation: state)
            }
            let blocked = StoreFixture.index([StoreFixture.entry(next.id, api: .init(major: 1, minor: 1))])
            #expect(listing(blocked).canRun)
            #expect(!listing(blocked).canInstall)
            #expect(listing(blocked).needsAppUpdate)
            #expect(listing(nil).canRun)
            #expect(!listing(nil).needsAppUpdate)
            #expect(listing(catalog).canUpdate && listing(catalog).isPinned && listing(catalog).canInstall)
            #expect(listing(catalog, .downloading(fraction: 0.4)).canCancel)
            #expect(!listing(catalog, .waitingForExit).canInstall)
            #expect(listing(catalog, .failed(.invalidPackage)).canInstall)
            #expect(listing(catalog, .cancelled).canInstall)
            #expect(!listing(catalog, .removing).canRun)
            let hidden = ExtensionIndex(
                .init(
                    revision: 2, featured: [], extensions: [],
                    unlisted: [next.id], revoked: []), host: .current)
            #expect(listing(hidden).canRun && listing(hidden).message != nil)
            let revoked = ExtensionIndex(
                .init(
                    revision: 3, featured: [next.id], extensions: [next],
                    revoked: [.init(id: next.id, versions: [local.version, next.version])]), host: .current)
            #expect(!listing(revoked).canRun)
            #expect(!listing(revoked).canUpdate)
            #expect(ExtensionStoreSearch().sections(in: revoked, counts: [next.id: 8]).isEmpty)
        }

        @Test func downloadProgressOnlyShowsAPercentageWhileReceivingBytes() {
            let entry = StoreFixture.entry("clock")
            let index = StoreFixture.index([entry])
            func listing(_ state: ExtensionInstallation) -> ExtensionStoreListing {
                ExtensionStoreListing(
                    id: entry.id, index: index, bundle: nil, record: ExtensionRecord(), installation: state)
            }

            let transfer = listing(.downloading(fraction: 0.625))
            #expect(transfer.badge == 0.625.formatted(.percent.precision(.fractionLength(0))))
            #expect(transfer.canCancel && !transfer.canInstall)
            #expect(listing(.queued).isQueued)
            for state in [ExtensionInstallation.queued, .verifying, .waitingForExit] {
                let pending = listing(state)
                #expect(pending.downloadFraction == nil)
                #expect(pending.canCancel && pending.badge == pending.message)
            }
            let cancelled = listing(.cancelled)
            #expect(cancelled.canInstall && !cancelled.canCancel)
            #expect(cancelled.downloadFraction == nil)
        }

        @Test func updateCenterSeparatesPinnedOffersAndCompletedUpdates() throws {
            let scratch = try ScratchDirectory()
            let stale = StoreFixture.entry("stale")
            let recent = StoreFixture.entry("recent")
            let first = StoreFixture.entry("first")
            let index = StoreFixture.index([stale, recent, first])
            func item(
                _ entry: ExtensionIndexFile.Entry, version: String, pinned: Bool = false,
                updated: Date? = nil
            ) -> ExtensionLibrary.Item {
                let manifest = ExtensionManifest(
                    api: .current, id: entry.id, name: entry.name, version: version,
                    description: entry.description,
                    author: entry.author, categories: entry.categories, icon: entry.icon,
                    permissions: entry.permissions, preferences: [], commands: entry.commands)
                return ExtensionLibrary.Item(
                    bundle: ExtensionBundle(
                        url: scratch.url, location: scratch.url, manifest: manifest,
                        origin: .store, iconStamp: 0),
                    record: ExtensionRecord(isPinned: pinned, lastUpdatedAt: updated))
            }

            func updates(pinned: Bool, downloading: Bool = false) -> ExtensionUpdates {
                let items = [
                    item(stale, version: "1.0.0", pinned: pinned, updated: .distantPast),
                    item(recent, version: recent.version, updated: .distantPast),
                    item(first, version: first.version)
                ]
                return ExtensionUpdates(items: items) { id in
                    let local = items.first { $0.id == id }
                    return ExtensionStoreListing(
                        id: id, index: index, bundle: local?.bundle,
                        record: local?.record ?? ExtensionRecord(),
                        installation: downloading && id == stale.id ? .downloading(fraction: 0.6) : nil)
                }
            }
            let pinned = updates(pinned: true)
            #expect(pinned.available.map(\.id) == [stale.id])
            #expect(pinned.recent.map(\.id) == [recent.id])
            #expect(!pinned.canUpdateAll)
            #expect(pinned.available.first?.listing.canInstall == true)
            #expect(pinned.available.first?.listing.versionChange == "1.0.0 → 2.0.0")
            #expect(pinned.available.first?.listing.installationMessage == nil)
            #expect(updates(pinned: false).canUpdateAll)
            let busy = updates(pinned: false, downloading: true)
            #expect(busy.available.first?.listing.downloadFraction == 0.6)
            #expect(!busy.canUpdateAll)
        }

        @Test func expandedNotesIncludeOnlyTheLatestReleaseAndItsSubheadings() {
            let blocks = MarkdownBlock.Document(
                """
                # Changelog

                ## 2.0.0

                ### Fixes

                Fixed search.

                ## 1.0.0

                Initial release.
                """
            ).blocks
            let entry = StoreFixture.entry("clock")
            #expect(
                ExtensionStoreMedia.document(blocks, for: entry, latestOnly: true) == [
                    .heading(level: 3, text: "Fixes"), .paragraph("Fixed search.")
                ])
            #expect(ExtensionStoreMedia.document(blocks, for: entry).last == .paragraph("Initial release."))
        }

        @Test func cancellingALateMediaResponseLeavesNoCachedFile() async throws {
            let scratch = try ScratchDirectory()
            let bytes = Data("late".utf8)
            let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let media = ExtensionStoreMedia(id: "test", path: "media/\(hash).md", kind: .readme)
            let waits = ControlledWaits()
            let task = Task {
                try await media.load(cache: scratch.url) { request, _ in
                    try? await waits.suspend(for: .zero)
                    let url = try #require(request.url)
                    return (
                        bytes,
                        try #require(
                            HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                    )
                }
            }
            let pending = try await waits.next()
            task.cancel()
            pending.release()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.url.path).isEmpty)
        }

        @Test func storeDocumentsReflowSoftBreaksAndKeepIntentionalBreaksAndCode() {
            let entry = StoreFixture.entry("coffee", name: "Coffee")
            let source =
                "# Coffee\n\nKeeps your Mac awake.\n\n## Usage\n\nA long\nline  \nNext\n\n- Start\n  here\n\n```\nsome\ncode\n```"
            let document = MarkdownBlock.Document(source, reflow: true)
            let blocks = ExtensionStoreMedia.document(document.blocks, for: entry)
            #expect(
                blocks == [
                    .heading(level: 2, text: "Usage"), .paragraph("A long line\nNext"),
                    .bulletList([.init(blocks: [.paragraph("Start here")], checked: nil)]),
                    .code(language: nil, text: "some\ncode")
                ])
            #expect(MarkdownBlock.Document("one\ntwo").blocks == [.paragraph("one\ntwo")])
        }

        @Test func detailFitsBothWindowsWithLongControlsAndNoArtwork() throws {
            let entry = StoreFixture.entry(
                "test", name: "A very long name for this particular test extension")
            let listing = ExtensionStoreListing(
                id: entry.id, index: StoreFixture.index([entry]), bundle: nil,
                record: ExtensionRecord(), installation: nil)
            for width in [Theme.Size.settingsDetailMinimum, Theme.Size.panelWidth] {
                let detail = ExtensionStoreDetail(
                    entry: entry, listing: listing, count: 100_000,
                    matchedCommand: "inspect", preview: .constant(nil), page: .constant(.commands)
                ) {
                    Button("Install") {}
                }
                let host = NSHostingController(rootView: detail)
                let fit = host.sizeThatFits(in: CGSize(width: width, height: 2_000))
                #expect(fit.width <= width)
                #expect(fit.height > 0)
            }
        }

        @Test func progressAndConfigureFitTheNarrowStore() {
            let entry = StoreFixture.entry("timer", name: "Project Timer")
            let width = Theme.Size.settingsDetailMinimum
            for state in [
                ExtensionInstallation.queued, .downloading(fraction: 0.62), .verifying, .waitingForExit
            ] {
                let listing = ExtensionStoreListing(
                    id: entry.id, index: StoreFixture.index([entry]), bundle: nil,
                    record: ExtensionRecord(), installation: state)
                let detail = ExtensionStoreDetail(
                    entry: entry, listing: listing, count: nil, matchedCommand: nil,
                    preview: .constant(nil), page: .constant(.commands)
                ) {
                    StoreTransferButton(listing: listing) {}
                    Button("Configure Extension") {}
                }
                let host = NSHostingController(rootView: detail)
                let fit = host.sizeThatFits(in: CGSize(width: width, height: 600))
                #expect(fit.width <= width)
                #expect(fit.height > 0 && fit.height <= 600)
            }
        }

        @Test func mediaRevalidatesTheCacheAndDoesNotAdoptChangedBytes() async throws {
            let scratch = try ScratchDirectory()
            let original = Data("first".utf8)
            let replacement = Data("second".utf8)
            func document(_ bytes: Data) -> ExtensionStoreMedia {
                let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                return ExtensionStoreMedia(id: "notes", path: "media/\(hash).md", kind: .readme)
            }
            func load(_ media: ExtensionStoreMedia, serving bytes: Data?) async throws -> Data {
                try await media.load(cache: scratch.url) { request, _ in
                    guard let bytes else { throw URLError(.notConnectedToInternet) }
                    let url = try #require(request.url)
                    #expect(url.host == "extensions.tinycast.dev")
                    return (
                        bytes,
                        try #require(
                            HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                    )
                }
            }
            #expect(try await load(document(original), serving: original) == original)
            #expect(try await load(document(original), serving: nil) == original)
            await #expect(throws: URLError.self) { try await load(document(replacement), serving: original) }
            #expect(try await load(document(original), serving: nil) == original)
            #expect(try await load(document(replacement), serving: replacement) == replacement)
            #expect(try await load(document(replacement), serving: nil) == replacement)
            let invalid = ExtensionStoreMedia(id: "notes", path: "../bad.md", kind: .readme)
            await #expect(throws: URLError.self) { try await load(invalid, serving: replacement) }
        }
    }
}
