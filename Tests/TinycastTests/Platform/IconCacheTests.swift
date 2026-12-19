import AppKit
import Foundation
import Observation
import Testing

@testable import Tinycast

extension PlatformSuite {
    /// Serialized because `IconCache`'s caches, generation and surface are the process's own.
    @MainActor
    @Suite("Icon Cache", .serialized)
    struct IconCacheTests {
        nonisolated private static let finder = "/System/Library/CoreServices/Finder.app"

        private static func appearance(dark: Bool) throws -> NSAppearance {
            try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
        }

        private static func pixelWidth(_ image: NSImage) -> Int {
            autoreleasepool { (image.representations.first as? NSBitmapImageRep)?.pixelsWide ?? 0 }
        }

        private static func rendered(_ source: NSImage, size: IconSize, frame: NSRect? = nil) throws -> Data {
            try autoreleasepool {
                let rep = try #require(
                    NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: size.pixels, pixelsHigh: size.pixels,
                        bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                        bytesPerRow: 0,
                        bitsPerPixel: 0))
                rep.size = NSSize(width: size.points, height: size.points)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                NSGraphicsContext.current?.imageInterpolation = .high
                source.draw(in: frame ?? NSRect(origin: .zero, size: rep.size))
                NSGraphicsContext.restoreGraphicsState()
                let bytes = try #require(rep.bitmapData)
                return Data(bytes: bytes, count: rep.bytesPerRow * rep.pixelsHigh)
            }
        }

        private static func ink(_ name: String) throws -> Int {
            let side = 32
            let symbol = try #require(NSImage(systemSymbolName: name, accessibilityDescription: nil))
            let rep = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                    samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4,
                    bitsPerPixel: 32))
            let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            symbol.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
            NSGraphicsContext.restoreGraphicsState()
            let bytes = try #require(rep.bitmapData)
            return stride(from: 3, to: side * side * 4, by: 4).reduce(0) { $0 + Int(bytes[$1]) }
        }

        // MARK: Generations

        @Test func aCurrentDecodePopulatesTheCache() {
            let generation = IconCacheGeneration()
            var stored: [Int] = []
            _ = generation.publish(1, capturedAt: generation.value) { stored.append($0) }
            #expect(stored == [1])
        }

        @Test func aStaleDecodeReachesItsCallerButNotTheCache() {
            var generation = IconCacheGeneration()
            let captured = generation.value
            generation.invalidate()
            var stored: [Int] = []
            #expect(generation.publish(2, capturedAt: captured) { stored.append($0) } == 2)
            #expect(stored.isEmpty)
        }

        // MARK: Rows

        @Test func unsizedConsumersKeepTheFullSize() {
            IconCache.invalidateStyled()
            #expect(Self.pixelWidth(IconCache.icon(forFile: Self.finder)) == 96)
        }

        /// Back to 24 after 29: a size that was replaced is drawn again rather than lost.
        @Test(arguments: [1, 2] as [CGFloat])
        func rowsFollowPointsAndBackingScale(_ scale: CGFloat) {
            IconCache.invalidateStyled()
            let full = IconCache.icon(forFile: Self.finder)
            for points: CGFloat in [24, 26, 29, 24] {
                let size = IconSize(points: points, scale: scale)
                let row = IconCache.icon(forFile: Self.finder, size: size)
                #expect(Self.pixelWidth(row) == Int(points * scale), "\(points)pt")
                #expect(
                    IconCache.cached(forFile: Self.finder, size: size) === row,
                    "a warm \(points)pt row is reused"
                )
                #expect(
                    IconCache.cached(forFile: Self.finder) === full,
                    "the full size survives a \(points)pt row")
                let other = IconSize(points: points + 1, scale: scale)
                #expect(
                    IconCache.cached(forFile: Self.finder, size: other) == nil, "\(points + 1)pt never hits")
            }
        }

        @Test func fractionalRowsRoundPixelsUp() {
            let row = IconCache.icon(forFile: Self.finder, size: IconSize(points: 26.4, scale: 2))
            #expect(Self.pixelWidth(row) == 53)
        }

        @Test func fileStampsSeparateRowsAndARestyleRegeneratesThem() {
            let size = IconSize(points: 24, scale: 2)
            let first = IconCache.icon(forFile: Self.finder, stamp: 1, size: size)
            let changed = IconCache.icon(forFile: Self.finder, stamp: 2, size: size)
            #expect(first !== changed)
            IconCache.invalidateStyled()
            #expect(IconCache.cached(forFile: Self.finder, stamp: 2, size: size) == nil)
            #expect(IconCache.icon(forFile: Self.finder, stamp: 2, size: size) !== changed)
        }

        @Test func replacingARowSizeReleasesThePreviousBitmap() {
            IconCache.invalidateStyled()
            defer { IconCache.invalidateStyled() }
            let previous = IconSize(points: 24, scale: 2)
            weak var old: NSImage?
            weak var oldBitmap: NSBitmapImageRep?
            autoreleasepool {
                let image = IconCache.icon(forFile: Self.finder, size: previous)
                old = image
                oldBitmap = image.representations.first as? NSBitmapImageRep
            }
            #expect(old != nil && oldBitmap != nil, "the cache holds the current row")
            autoreleasepool {
                _ = IconCache.icon(forFile: Self.finder, size: IconSize(points: 29, scale: 2))
            }
            #expect(old == nil && oldBitmap == nil)
            #expect(IconCache.cached(forFile: Self.finder, size: previous) == nil, "sizes do not accumulate")
        }

        nonisolated private static let renderedApps = [
            finder, "/System/Applications/Calculator.app", "/System/Applications/Calendar.app",
            "/System/Applications/Notes.app", "/System/Applications/System Settings.app",
            "/System/Applications/Preview.app"
        ]

        nonisolated private static let rowShapes = [false, true].flatMap { dark in
            [1, 2].flatMap { scale in [24, 26, 29].map { (dark, CGFloat(scale), CGFloat($0)) } }
        }

        @Test(arguments: renderedApps, rowShapes)
        func aRowRendersTheSameBytesAsTheFullIconAtItsSize(
            _ path: String, _ shape: (Bool, CGFloat, CGFloat)
        ) throws {
            let (dark, scale, points) = shape
            let size = IconSize(points: points, scale: scale)
            var bytes: (baseline: Data, row: Data)?
            try Self.appearance(dark: dark).performAsCurrentDrawingAppearance {
                IconCache.invalidateStyled()
                bytes = try? (
                    Self.rendered(IconCache.icon(forFile: path), size: size),
                    Self.rendered(IconCache.icon(forFile: path, size: size), size: size)
                )
            }
            let rendered = try #require(bytes)
            #expect(rendered.baseline == rendered.row)
        }

        @Test(arguments: 0...255)
        func fittingKeepsGeometryAcrossTheAlphaThreshold(_ alpha: Int) throws {
            let size = IconSize(points: 48, scale: 2)
            let source = NSImage(size: NSSize(width: 96, height: 96), flipped: false) { _ in
                NSColor(deviceRed: 0.4, green: 0.6, blue: 0.8, alpha: CGFloat(alpha) / 255).setFill()
                NSRect(x: 24, y: 36, width: 48, height: 24).fill()
                return true
            }
            let painted: CGFloat = alpha >= 16 ? 0.5 : IconCache.appIconExtent
            let side = size.points * 0.76 / painted
            let inset = (size.points - side) / 2
            let expected = try Self.rendered(
                source, size: size, frame: NSRect(x: inset, y: inset, width: side, height: side))
            let (fitted, cost) = IconCache.fitted(source, to: 0.76)
            #expect(try Self.rendered(fitted, size: size) == expected)
            #expect(cost == 96 * 96 * 4, "the cost is the bitmap's")
        }

        // MARK: Asynchronous loads

        @Test func anEntryLoadCarriesItsSizeOffMainAndCachesUnderIt() async throws {
            let size = IconSize(points: 26, scale: 2)
            let finder = URL(filePath: Self.finder)
            IconCache.invalidateStyled()
            let image = try #require(await IconCache.loadAsync(.file(stamp: 3), fileURL: finder, size: size))
            #expect(Self.pixelWidth(image) == 52)
            #expect(IconCache.cached(.file(stamp: 3), fileURL: finder, size: size) === image)
        }

        @Test func aMissingPathStaysAPlaceholder() async {
            let size = IconSize(points: 26, scale: 2)
            #expect(await IconCache.loadAsync(forFile: "/no-such-application.app", size: size) == nil)
        }

        @Test func aSymbolLoadUsesTheExistingRenderingPath() async {
            let size = IconSize(points: 26, scale: 2)
            let symbol = await IconCache.loadAsync(
                .symbol("star"), fileURL: URL(filePath: Self.finder), size: size)
            #expect(symbol === IconCache.symbolIcon(named: "star"))
        }

        // MARK: Symbols

        @Test(arguments: [false, true])
        func theSmileyResolvesToItsOutlineAndTheInverseStaysFilled(_ dark: Bool) throws {
            let smile = SystemSymbolName.resolve("face.smiling", isDark: dark)
            let other = smile == "face.smiling" ? "face.smiling.inverse" : "face.smiling"
            let filled = SystemSymbolName.resolve("face.smiling.inverse", isDark: dark)
            var inks: (smile: Int, other: Int, filled: Int)?
            try Self.appearance(dark: dark).performAsCurrentDrawingAppearance {
                inks = try? (Self.ink(smile), Self.ink(other), Self.ink(filled))
            }
            let ink = try #require(inks)
            #expect(ink.smile < ink.other)
            #expect(ink.filled > ink.smile)
        }

        @Test func otherSymbolsKeepTheirName() {
            #expect(SystemSymbolName.resolve("star", isDark: true) == "star")
        }

        // MARK: Style

        @Test func aRestyleDropsTheCacheAndMovesTheGeneration() {
            let before = IconCache.style.generation
            let warm = IconCache.symbolIcon(named: "star")
            #expect(IconCache.cachedSymbol(named: "star") === warm, "a drawn tile is cached")
            IconCache.invalidateStyled()
            #expect(IconCache.style.generation == before + 1)
            #expect(IconCache.cachedSymbol(named: "star") == nil)
            #expect(
                IconRequest("star").generation == IconCache.style.generation,
                "a request carries the generation")
            #expect(IconRequest("star") != IconRequest("moon"), "the view's own key still separates requests")
        }

        /// `.initial` and every repeat notification must not invalidate; only a real move may.
        @Test func onlyAChangedSurfaceInvalidates() {
            IconCache.setDarkSurface(true)
            defer { IconCache.setDarkSurface(true) }
            let settled = IconCache.style.generation
            IconCache.setDarkSurface(true)
            #expect(IconCache.style.generation == settled, "re-asserting the same surface is free")
            IconCache.setDarkSurface(false)
            #expect(IconCache.style.generation == settled + 1)
        }

        private static func tintedDark(_ tint: String, in scratch: ScratchDefaults) {
            scratch.defaults.set("TintedDark", forKey: "AppleIconAppearanceTheme")
            scratch.defaults.set(tint, forKey: "AppleIconAppearanceTintColor")
        }

        @Test func tilesReadTheSelectedSystemTint() throws {
            let scratch = try ScratchDefaults("icon-style")
            Self.tintedDark("Blue", in: scratch)
            #expect(IconStyleSignal(defaults: scratch.defaults).tileTheme.tint == .preset(.blue))
        }

        @Test func aTintOnlyChangeKeepsMaterialAndShadeAndInvalidatesTheTile() async throws {
            let scratch = try ScratchDefaults("icon-style")
            Self.tintedDark("Blue", in: scratch)
            let style = IconStyleSignal(defaults: scratch.defaults)
            let blue = style.tileTheme
            await confirmation("the tile's observation is invalidated") { invalidated in
                withObservationTracking {
                    _ = style.tileTheme
                } onChange: {
                    invalidated()
                }
                Self.tintedDark("Red", in: scratch)
                style.bump()
            }
            let red = style.tileTheme
            #expect(red.tint == .preset(.red))
            #expect(red.material == blue.material)
            #expect(red.shade == blue.shade)
        }

        @Test func colorfulTilesSkipTheSystemTint() throws {
            let scratch = try ScratchDefaults("icon-style")
            Self.tintedDark("Red", in: scratch)
            let style = IconStyleSignal(defaults: scratch.defaults)
            style.tilesFollowSystem = false
            #expect(style.tileTheme == .standard)
        }

        /// A probe that rendered nothing would strand every restyle until the settle deadline expired.
        @Test func theStyleProbeRendersTheSameBytesForAnUnchangedStyle() throws {
            let first = try #require(IconCache.styleFingerprint())
            #expect(IconCache.styleFingerprint() == first)
        }
    }
}
