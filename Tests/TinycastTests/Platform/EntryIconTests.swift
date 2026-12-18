import AppKit
import Foundation
import Testing

@testable import Tinycast

extension PlatformSuite {
    /// On the main actor, like `IconCacheTests`, so a cache check never straddles another test's restyle.
    @MainActor
    @Suite("Entry Icons")
    struct EntryIconTests {
        private static let calculator = URL(filePath: "/System/Applications/Calculator.app")

        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("entry-icon")
        }

        // MARK: Identity

        /// Two icons that render differently but print the same would share a bitmap.
        @Test func everyCasePrintsDistinctly() {
            let icons: [EntryIcon] = [
                .file(stamp: 0), .file(stamp: 1), .symbol("star"), .symbol("bolt"),
                .tile(symbol: "star", tint: .red),
                .tile(symbol: "star", tint: .blue), .tile(symbol: "bolt", tint: .red),
                .image(path: "/tmp/a.png", stamp: 0), .image(path: "/tmp/a.png", stamp: 1),
                .image(path: "/tmp/b.png", stamp: 0)
            ]
            #expect(Set(icons.map { "\($0)" }).count == icons.count)
        }

        /// Hashable is what `.task(id:)` compares, so a re-skin has to read as a different value.
        @Test(arguments: [
            (EntryIcon.symbol("star"), EntryIcon.symbol("bolt")),
            (.tile(symbol: "star", tint: .red), .tile(symbol: "star", tint: .blue)),
            (.symbol("star"), .tile(symbol: "star", tint: .red)),
            (.image(path: "/tmp/a.png", stamp: 0), .image(path: "/tmp/a.png", stamp: 1)),
            (.file(stamp: 0), .file(stamp: 1))
        ])
        func aReskinReadsAsADifferentValue(_ icon: EntryIcon, _ reskinned: EntryIcon) {
            #expect(icon != reskinned)
        }

        @Test func hashingCollapsesOnlyEqualValues() {
            #expect(EntryIcon.symbol("star") == EntryIcon.symbol("star"))
            #expect(Set([EntryIcon.file(stamp: 0), .symbol("star"), .file(stamp: 0)]).count == 2)
        }

        // MARK: Drawing

        /// Each case has to reach its own path. A wrong branch would silently draw the fallback.
        @Test(arguments: [EntryIcon.file(stamp: 0), .symbol("star"), .tile(symbol: "star", tint: .red)])
        func everyCaseDraws(_ icon: EntryIcon) {
            #expect(IconCache.icon(for: icon, fileURL: Self.calculator).size.width > 0)
        }

        /// A second ask must hit the cache, not redraw: that is what keeps a scrolled list cheap.
        @Test func askingTwiceGivesTheSameBitmap() throws {
            let first = try #require(
                IconCache.icon(for: .symbol("gear"), fileURL: Self.calculator).tiffRepresentation)
            let second = IconCache.icon(for: .symbol("gear"), fileURL: Self.calculator).tiffRepresentation
            #expect(first == second)
        }

        @Test func aColdIconIsNotReportedWarm() {
            let cold = EntryIcon.symbol("nonexistent.glyph.\(UUID().uuidString)")
            #expect(IconCache.cached(cold, fileURL: Self.calculator) == nil)
        }

        @Test func aDrawnIconIsReportedWarm() {
            let warm = EntryIcon.symbol("bookmark")
            _ = IconCache.icon(for: warm, fileURL: Self.calculator)
            #expect(IconCache.cached(warm, fileURL: Self.calculator) != nil)
        }

        // MARK: Restamping

        /// The reported bug: a path-only cache key kept painting the first decode.
        @Test func aChangedIconRetiresTheCachedBitmap() throws {
            let bundle = scratch.url.appending(path: "Fixture.app", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
            let cold = FileIconStamp.value(for: bundle)
            #expect(FileIconStamp.value(for: bundle) == cold, "an untouched bundle keeps its stamp")
            _ = IconCache.icon(for: .file(stamp: cold), fileURL: bundle)
            #expect(
                IconCache.cached(.file(stamp: cold), fileURL: bundle) != nil, "the first decode is cached")

            try Data([0]).write(to: URL(filePath: bundle.path + "/Icon\r"))
            let warm = FileIconStamp.value(for: bundle)
            #expect(warm != cold, "gaining a custom icon moves the stamp")
            #expect(
                IconCache.cached(.file(stamp: warm), fileURL: bundle) == nil,
                "the moved stamp misses the old decode")
        }
    }
}
