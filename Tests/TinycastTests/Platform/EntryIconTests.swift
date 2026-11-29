import AppKit
import Foundation
import Testing

@testable import Tinycast

/// On the main actor, like `IconCacheTests`, so a cache check never straddles another test's restyle.
@MainActor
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
            .artwork(path: "/tmp/a.png", extent: 0.76), .artwork(path: "/tmp/a.png", extent: 0.83),
            .artwork(path: "/tmp/b.png", extent: 0.76)
        ]
        #expect(Set(icons.map { "\($0)" }).count == icons.count)
    }

    /// Hashable is what `.task(id:)` compares, so a re-skin has to read as a different value.
    @Test(arguments: [
        (EntryIcon.symbol("star"), EntryIcon.symbol("bolt")),
        (.tile(symbol: "star", tint: .red), .tile(symbol: "star", tint: .blue)),
        (.symbol("star"), .tile(symbol: "star", tint: .red)),
        (.artwork(path: "/tmp/a.png", extent: 0.76), .artwork(path: "/tmp/a.png", extent: 0.83)),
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

    /// The whole point of carrying `extent`: one file, two sizes, and neither serves the other.
    @Test func oneFileAtTwoExtentsDrawsTwoSizes() throws {
        let png = try redSquarePNG()
        let small = IconCache.icon(for: .artwork(path: png.path, extent: 0.60), fileURL: png)
        let large = IconCache.icon(for: .artwork(path: png.path, extent: 0.90), fileURL: png)
        let smallInk = try #require(try inkExtent(of: small))
        let largeInk = try #require(try inkExtent(of: large))
        #expect(smallInk < largeInk)
        #expect(small.tiffRepresentation != large.tiffRepresentation, "two extents share no cache entry")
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
        #expect(IconCache.cached(.file(stamp: cold), fileURL: bundle) != nil, "the first decode is cached")

        try Data([0]).write(to: URL(filePath: bundle.path + "/Icon\r"))
        let warm = FileIconStamp.value(for: bundle)
        #expect(warm != cold, "gaining a custom icon moves the stamp")
        #expect(
            IconCache.cached(.file(stamp: warm), fileURL: bundle) == nil,
            "the moved stamp misses the old decode")
    }

    // MARK: Fixtures

    /// A red square filling its canvas, so fitting it to an extent is visible in the result.
    private func redSquarePNG() throws -> URL {
        let side = 256
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: side, height: side).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = scratch.url.appending(path: "fixture.png")
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    /// The larger side of the alpha bounding box, as a share of the canvas; nil when nothing drew.
    private func inkExtent(of image: NSImage) throws -> CGFloat? {
        let side = 96
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: side, height: side)
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        let inked = (0..<side).flatMap { y in
            (0..<side).compactMap { x in (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.06 ? (x, y) : nil
            }
        }
        guard let minX = inked.map(\.0).min(), let maxX = inked.map(\.0).max(),
            let minY = inked.map(\.1).min(), let maxY = inked.map(\.1).max()
        else { return nil }
        return CGFloat(max(maxX - minX + 1, maxY - minY + 1)) / CGFloat(side)
    }
}
