import Foundation
import Testing

@testable import Tinycast

extension RaycastTests {
    @Test func textAndExistingImagesImportWhileMissingImagesAreCountedPinnedOrNot() throws {
        let result = try Self.importClipboard(
            [
                Self.entry(
                    pinned: "true",
                    Self.text("<b>rich text</b>", mimeType: "text/html"),
                    Self.text("plain text", mimeType: "text/plain;charset=utf-8"),
                    Self.image("/synthetic/text.png")),
                Self.entry(pinned: "false", Self.text("ordinary")),
                Self.entry(pinned: "true", Self.image("/synthetic/pin.png")),
                Self.entry(pinned: "true", Self.image("/synthetic/missing.png")),
                Self.entry(pinned: "false", Self.image("/synthetic/missing.png"))
            ], existingImages: ["/synthetic/pin.png"])
        #expect(result.items.map(\.text) == ["plain text", "ordinary", nil])
        #expect(result.items.map(\.imagePath) == [nil, nil, "/synthetic/pin.png"])
        #expect(result.missing == 2)
    }

    @Test func plainTextWinsOverRichTextAndImages() throws {
        let clip = try Self.onlyClip(
            Self.entry(
                pinned: "true",
                Self.text("<b>rich text</b>", mimeType: "text/html"),
                Self.text("plain text", mimeType: "text/plain;charset=utf-8"),
                Self.image("/synthetic/text.png")),
            existingImages: ["/synthetic/text.png"])
        #expect(clip.kind == .text)
        #expect(clip.text == "plain text")
        #expect(clip.imagePath == nil)
        #expect(clip.sourceBundleID == nil)
    }

    @Test func aPinnedTextKeepsItsFractionalCreationDateAsItsPinDate() throws {
        let clip = try Self.onlyClip(
            Self.entry(createdAt: "2001-01-01T00:00:00.123Z", pinned: "true", Self.text("pinned")))
        #expect(abs(clip.createdAt.timeIntervalSince1970 - 978_307_200.123) < 0.000_001)
        #expect(clip.isPinned)
        #expect(clip.pinnedAt == clip.createdAt)
    }

    @Test func aPinnedImageKeepsItsPathWholeSecondDateAndPin() throws {
        let clip = try Self.onlyClip(
            Self.entry(createdAt: "2001-01-02T00:00:00Z", pinned: "true", Self.image("/synthetic/pin.png")),
            existingImages: ["/synthetic/pin.png"])
        #expect(clip.kind == .image)
        #expect(clip.text == nil)
        #expect(clip.imagePath == "/synthetic/pin.png")
        #expect(clip.sourceBundleID == nil)
        #expect(clip.createdAt == Date(timeIntervalSince1970: 978_393_600))
        #expect(clip.isPinned)
        #expect(clip.pinnedAt == clip.createdAt)
    }

    @Test func anExplicitFalseStaysUnpinned() throws {
        let clip = try Self.onlyClip(Self.entry(pinned: "false", Self.text("ordinary")))
        #expect(!clip.isPinned)
    }

    @Test func emptyTextFallsThroughToAnImage() throws {
        let clip = try Self.onlyClip(
            Self.entry(pinned: "true", Self.text(""), Self.image("/synthetic/pin.png")),
            existingImages: ["/synthetic/pin.png"])
        #expect(clip.kind == .image)
    }

    @Test(arguments: [nil, "null", #""true""#, #""false""#, "0", "1", "42", "1.0", "[]", #"{"pinned":true}"#])
    func aMalformedOrMissingPinKeepsTheTextUnpinned(_ pinned: String?) throws {
        let clip = try Self.onlyClip(Self.entry(pinned: pinned, Self.text("malformed")))
        #expect(!clip.isPinned)
    }

    @Test(arguments: ["invalid", "", nil])
    func anUnreadableCreationDateFallsBackToTheClockForItsPinToo(_ createdAt: String?) throws {
        let clip = try Self.onlyClip(Self.entry(createdAt: createdAt, pinned: "true", Self.text("fallback")))
        #expect(clip.createdAt == Self.clock)
        #expect(clip.isPinned)
        #expect(clip.pinnedAt == clip.createdAt)
    }

    @Test func missingClipboardHistoryImportsNothing() {
        let result = RaycastClipboardImport.parse(nil, now: Date.init, fileExists: { _ in false })
        #expect(result.items.isEmpty)
        #expect(result.missing == 0)
    }

    // MARK: - Retention

    @MainActor
    @Test func importKeepsOldPinsAndPrunesOldUnpinnedText() throws {
        let scratch = try ScratchDirectory("raycast-clipboard")
        let store = ClipboardStore(directory: scratch.url.appending(path: "history"))
        #expect(store.maxAge == ClipboardRetention.threeMonths.maxAge)

        #expect(store.importEntries(try Self.retentionCandidates()) == 5)

        #expect(store.search("", filter: .all).compactMap(\.text) == Self.retainedTexts)
        store.enforceLimits()
        #expect(store.items.filter(\.isPinned).count == 3)
    }

    @MainActor
    @Test func importedPinsAndPruningSurviveAReload() throws {
        let scratch = try ScratchDirectory("raycast-clipboard")
        let directory = scratch.url.appending(path: "history")
        let store = ClipboardStore(directory: directory)
        _ = store.importEntries(try Self.retentionCandidates())
        store.enforceLimits()
        store.close()

        let reopened = ClipboardStore(directory: directory)
        reopened.load()

        #expect(reopened.search("", filter: .all).compactMap(\.text) == Self.retainedTexts)
        #expect(reopened.items.filter(\.isPinned).allSatisfy { $0.pinnedAt == $0.createdAt })
        #expect(reopened.items.contains { $0.isPinned && $0.imagePath == "/synthetic/retained.png" })
    }

    // MARK: - Fixtures

    private static let clock = Date(timeIntervalSince1970: 1_700_000_000)

    /// The old pins in date order, then the recent text; the old unpinned text is pruned.
    private static let retainedTexts = ["earlier pin", "later pin", "recent ordinary"]

    /// Two old pins, old and recent unpinned text, and an old pinned image.
    private static func retentionCandidates() throws -> [ClipboardItem] {
        try importClipboard(
            [
                entry(createdAt: "2001-01-02T00:00:00Z", pinned: "true", text("later pin")),
                entry(pinned: "true", text("earlier pin")),
                entry(pinned: "false", text("expired ordinary")),
                entry(createdAt: Date().ISO8601Format(), pinned: "false", text("recent ordinary")),
                entry(createdAt: "2001-01-03T00:00:00Z", pinned: "true", image("/synthetic/retained.png"))
            ], existingImages: ["/synthetic/retained.png"]
        ).items
    }

    private static func text(_ content: String, mimeType: String = "text/plain") -> [String: String] {
        ["mimeType": mimeType, "content": content]
    }

    private static func image(_ path: String) -> [String: String] {
        ["mimeType": "image/png", "contentType": "url", "content": path]
    }

    /// One history entry; `pinned` is the JSON its `pinned` field holds, absent when `nil`.
    private static func entry(
        createdAt: String? = "2001-01-01T00:00:00.123Z", pinned: String?,
        _ representations: [String: String]...
    ) throws -> [String: Any] {
        var entry: [String: Any] = ["items": [["representations": representations]]]
        entry["createdAt"] = createdAt
        if let pinned {
            entry["pinned"] = try JSONSerialization.jsonObject(
                with: Data(pinned.utf8), options: .fragmentsAllowed)
        }
        return entry
    }

    /// Round-trips through JSON, so the parser sees the Foundation values a real export decodes to.
    private static func importClipboard(
        _ entries: [[String: Any]], existingImages: Set<String> = []
    ) throws -> (items: [ClipboardItem], missing: Int) {
        let data = try JSONSerialization.data(withJSONObject: ["clipboardEntries": entries])
        return RaycastClipboardImport.parse(
            try JSONSerialization.jsonObject(with: data), now: { clock },
            fileExists: existingImages.contains)
    }

    private static func onlyClip(
        _ entry: [String: Any], existingImages: Set<String> = []
    ) throws -> ClipboardItem {
        let items = try importClipboard([entry], existingImages: existingImages).items
        try #require(items.count == 1)
        return try #require(items.first)
    }
}
