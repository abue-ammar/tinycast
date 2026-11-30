import Foundation
import SQLite3
import Testing

@testable import Tinycast

extension ClipboardTextTests {
    @Test func aDisabledStoreDoesNoExtractionWork() throws {
        let (store, invoice) = try history()
        #expect(!store.textSearchEnabled)
        #expect(store.nextExtractionItem() == nil)
        #expect(try !Self.hasExtractionTable(at: store.dbURL))
        #expect(store.search("invoice", filter: .all).first?.id == invoice.id)
    }

    @Test func enablingBackfillsExistingHistory() throws {
        let (store, invoice) = try history()
        try #require(store.setTextSearchEnabled(true))
        #expect(store.nextExtractionItem()?.id == invoice.id)
    }

    @Test func recognizedTextIsSearchableWithoutChangingTheClip() async throws {
        let (store, invoice) = try history()
        try #require(store.setTextSearchEnabled(true))
        #expect(
            store.setExtractedText(
                "Receipt ZX https://example.com", for: invoice, generation: store.extractionGeneration))

        #expect(store.search("Receipt", filter: .all).isEmpty)
        let settled = await Self.settledSearch("Receipt", filter: .all, in: store)
        #expect(settled.first?.id == invoice.id)
        #expect(store.items.first?.text == invoice.text)
        #expect(await Self.settledSearch("Receipt", filter: .link, in: store).isEmpty)
        #expect(await Self.settledSearch("Receipt", filter: .text, in: store).isEmpty)
        #expect(await Self.settledSearch("zx", filter: .file, in: store).contains { $0.id == invoice.id })
    }

    @Test func pinningAndUnpinningKeepTheOCRMatchSynchronously() async throws {
        let (store, invoice) = try recognizedHistory()
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.id == invoice.id)

        store.togglePinned(invoice)
        #expect(store.search("Receipt", filter: .all).first?.isPinned == true)
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.isPinned == true)

        store.togglePinned(try #require(store.items.first))
        #expect(store.search("Receipt", filter: .all).first?.id == invoice.id)
    }

    @Test func aPromotedOCRMatchComesFirst() async throws {
        let (store, invoice) = try recognizedHistory()
        store.addText("newest", sourceBundleID: nil)
        store.promote(invoice)
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.id == invoice.id)
    }

    @Test func turningSearchOffDropsOCRMatchesAndKeepsOrdinarySearch() async throws {
        let (store, invoice) = try recognizedHistory()
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.id == invoice.id)

        try #require(store.setTextSearchEnabled(false))
        #expect(store.search("Receipt", filter: .all).isEmpty)
        #expect(store.search("invoice", filter: .all).first?.id == invoice.id)
    }

    @Test func reopeningNeitherOptsInNorRestartsExtraction() async throws {
        let (store, invoice) = try recognizedHistory()
        try #require(store.setTextSearchEnabled(false))
        store.addText("new while off", sourceBundleID: nil)
        store.promote(try #require(store.items.first { $0.id == invoice.id }))

        store.close()
        store.open()
        store.load()
        #expect(!store.textSearchEnabled)
        #expect(store.nextExtractionItem() == nil)

        try #require(store.setTextSearchEnabled(true))
        #expect(store.nextExtractionItem() == nil)
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.id == invoice.id)
    }

    @Test func deletingAClipDropsItsMatchesAndRejectsLateText() async throws {
        let (store, invoice) = try recognizedHistory()
        #expect(await Self.settledSearch("Receipt", filter: .all, in: store).first?.id == invoice.id)

        store.remove(invoice)
        #expect(store.search("Receipt", filter: .all).isEmpty)
        #expect(!store.setExtractedText("late", for: invoice, generation: store.extractionGeneration))
    }

    @Test func retentionDropsACachedMatchOutsideTheResidentWindow() async throws {
        let (store, _) = try recognizedHistory()
        let old = ClipboardItem(
            imagePath: "/tmp/old.png", createdAt: Date().addingTimeInterval(-86_400 * 7), sourceBundleID: nil)
        store.importEntries([old] + (0..<1005).map { ClipboardItem(text: "new \($0)", sourceBundleID: nil) })
        try #require(!store.items.contains { $0.id == old.id })
        try #require(
            store.setExtractedText("archive document", for: old, generation: store.extractionGeneration))
        #expect(await Self.settledSearch("archive", filter: .image, in: store).first?.id == old.id)

        store.maxAge = 86_400
        store.enforceLimits()
        #expect(store.search("archive", filter: .image).isEmpty)
    }

    @Test func clearingDiscardsLateExtractionAndSearch() async throws {
        let (store, _) = try recognizedHistory()
        store.addFiles(["/tmp/pinned.pdf"], sourceBundleID: nil)
        let pinned = try #require(store.items.first)
        store.togglePinned(pinned)
        _ = store.search("Receipt", filter: .all)
        let pending = try #require(store.textSearchTask)
        let generation = store.extractionGeneration

        store.clearAll()
        try #require(store.items.contains { $0.id == pinned.id })
        #expect(!store.setExtractedText("late", for: pinned, generation: generation))
        // A filter that starts no OCR query leaves a cache the stale query would publish to.
        _ = store.search("Receipt", filter: .text)
        await confirmation(expectedCount: 0) { published in
            store.onSearchResultsChanged = { _, _, _ in published() }
            await pending.value
            store.onSearchResultsChanged = nil
        }
        #expect(store.setExtractedText("late", for: pinned, generation: store.extractionGeneration))
    }

    /// A history whose only clip is a PDF named "invoice", with text search off.
    private func history() throws -> (ClipboardStore, ClipboardItem) {
        let store = ClipboardStore(directory: scratch.url.appending(path: "history"))
        store.maxAge = ClipboardRetention.forever.maxAge
        store.addFiles(["/tmp/invoice.pdf"], sourceBundleID: nil)
        return (store, try #require(store.items.first))
    }

    /// The same history with text search on and "Receipt ZX" recognized in the PDF.
    private func recognizedHistory() throws -> (ClipboardStore, ClipboardItem) {
        let (store, invoice) = try history()
        try #require(store.setTextSearchEnabled(true))
        try #require(
            store.setExtractedText(
                "Receipt ZX https://example.com", for: invoice, generation: store.extractionGeneration))
        return (store, invoice)
    }

    private static func hasExtractionTable(at url: URL) throws -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        try #require(sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = "SELECT name FROM sqlite_master WHERE name = 'item_text'"
        try #require(sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK)
        return sqlite3_step(statement) == SQLITE_ROW
    }
}
