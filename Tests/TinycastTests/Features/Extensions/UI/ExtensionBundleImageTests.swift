import AppKit
import ImageIO
import SwiftUI
import Synchronization
import Testing
import UniformTypeIdentifiers

@testable import Tinycast

extension ExtensionsSuite.UI {
    @MainActor
    @Suite("Bundle Images")
    struct ExtensionBundleImageTests {
        private typealias MenuArtwork = ExtensionBundle.MenuArtwork

        private static let bundle = ExtensionBundle(
            url: URL(filePath: "/nonexistent/hello.tcext"),
            location: URL(filePath: "/nonexistent/hello.tcext"),
            manifest: ExtensionManifest(
                id: "hello", name: "Hello", version: "1.0.0", description: "A test extension.",
                author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
                commands: [ExtensionManifest.Command(name: "clock", title: "Clock", mode: .menuBar)]),
            origin: .store, iconStamp: 0)

        @Test func anUntintedSymbolStaysATemplateFittedToTheSide() throws {
            let image = try #require(ExtensionBundle.nsImage(.symbol("clock"), side: 16))
            #expect(image.isTemplate)
            #expect(max(image.size.width, image.size.height) == 16)
        }

        @Test func aSymbolTintedPrimaryStaysATemplate() throws {
            #expect(
                try #require(ExtensionBundle.nsImage(.symbol("clock", tint: .primary), side: 16)).isTemplate)
        }

        @Test func aColouredSymbolIsNoTemplate() throws {
            #expect(try !#require(ExtensionBundle.nsImage(.symbol("clock", tint: .red), side: 16)).isTemplate)
        }

        @Test func aMaskedUntintedSymbolStaysATemplate() throws {
            let masked = ExtensionUI.Image(.symbol("clock"), mask: .circle)
            #expect(try #require(ExtensionBundle.nsImage(masked, side: 16)).isTemplate)
        }

        @Test(arguments: [false, true])
        func statusMenuArtworkReusesThumbnailsAndRefreshesReplacedFiles(isAsset: Bool) async throws {
            let scratch = try ScratchDirectory("status-artwork")
            let bundle = ExtensionBundle(
                url: scratch.url, location: scratch.url, manifest: Self.bundle.manifest, origin: .store,
                iconStamp: 0)
            let root = isAsset ? bundle.assetsURL : scratch.url
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let name = "preview.png"
            let url = root.appending(path: name)
            let source: MenuArtwork.Source = isAsset ? .asset(name) : .dataFile(name)
            try Self.writePNG(width: 128, to: url)
            let originalDate = try #require(
                url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)

            let cold = await MenuArtwork.prepare(
                [source], in: bundle, dataFolder: scratch.url, reusing: [:])
            let original = try #require(cold[source]?.image)
            #expect(original.width == 64)
            let warm = await MenuArtwork.prepare(
                [source], in: bundle, dataFolder: scratch.url, reusing: cold)
            #expect(warm[source]?.image === original)

            let replacement = root.appending(path: "replacement.png")
            try Self.writePNG(width: 12, to: replacement)
            try FileManager.default.setAttributes(
                [.modificationDate: originalDate], ofItemAtPath: replacement.path)
            try #require(rename(replacement.path, url.path) == 0)
            let refreshed = await MenuArtwork.prepare(
                [source], in: bundle, dataFolder: scratch.url, reusing: warm)
            let updated = try #require(refreshed[source]?.image)
            #expect(updated !== original)
            #expect(updated.width != original.width || updated.height != original.height)

            try FileManager.default.removeItem(at: url)
            let deleted = await MenuArtwork.prepare(
                [source], in: bundle, dataFolder: scratch.url, reusing: refreshed)
            #expect(deleted[source] == nil)
        }

        @Test(arguments: [false, true])
        func aDecodingPictureKeepsTheLastOneAndNeverShowsTheTitle(replacesASymbol: Bool) throws {
            let scratch = try ScratchDirectory("status-artwork-pending")
            let id = ExtensionCommandID(extensionID: "hello", command: "clock")
            let snapshots = ExtensionSnapshotStore(fileURL: scratch.url.appending(path: "snapshots.json"))
            let picture = ExtensionUI.MenuBar(image: .asset("picture.png"), sections: [])
            snapshots.setMenuBar(
                replacesASymbol ? .init(image: .symbol("clock"), sections: []) : picture, for: id)
            let status = NSStatusBar().statusItem(withLength: NSStatusItem.variableLength)
            let item = ExtensionStatusItemController(
                id: id, title: "Clock", bundle: Self.bundle, snapshots: snapshots, status: status
            ) { _, _, _ in nil }
            defer { item.remove() }
            let button = try #require(status.button)
            let shown = button.image
            if replacesASymbol {
                try #require(shown != nil)
                snapshots.setMenuBar(picture, for: id)
                item.clearSnapshot()
            }
            #expect(button.image === shown)
            #expect(button.title.isEmpty)
        }

        private static let svg = Data(
            """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 24">
              <circle cx="24" cy="12" r="10" fill="currentColor"/>
            </svg>
            """.utf8)

        @Test func commandIconsInheritTintAndRejectEscapingAssets() throws {
            let scratch = try ScratchDirectory("command-icon")
            let url = scratch.url.appending(path: "icon-probe.tcext", directoryHint: .isDirectory)
            let resources = url.appending(path: "Contents/Resources", directoryHint: .isDirectory)
            let assets = resources.appending(path: "assets", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
            let icon = assets.appending(path: "inspect.svg")
            try Self.svg.write(to: icon)
            let outside = scratch.url.appending(path: "outside.svg")
            try Self.svg.write(to: outside)
            try FileManager.default.createSymbolicLink(
                at: assets.appending(path: "outside.svg"), withDestinationURL: outside)
            let commands: [ExtensionManifest.Command] = [
                .init(name: "inspect", title: "Inspect", mode: .view, icon: .init(svg: "assets/inspect.svg")),
                .init(name: "review", title: "Review", mode: .view),
                .init(name: "other", title: "Other", mode: .view, icon: .init(svg: "assets/outside.svg")),
                .init(
                    name: "unknown", title: "Unknown", mode: .view,
                    icon: .init(symbol: "no.such.symbol", tint: .red)),
                .init(
                    name: "stop", title: "Stop", mode: .noView, icon: .init(symbol: "stop.fill", tint: .red))
            ]
            let manifest = ExtensionManifest(
                api: .current, id: "icon-probe", name: "Icon Probe", version: "1.0.0",
                description: "Test bundle",
                author: .init(name: "Test", github: "test"), categories: ["test"],
                icon: .init(symbol: "mug.fill", tint: .brown), permissions: [], preferences: [],
                commands: commands)
            try JSONEncoder().encode(manifest).write(to: resources.appending(path: "extension.json"))
            let bundle = try ExtensionBundle.load(at: url, origin: .store)
            #expect(bundle.icon() == TileArtwork(symbol: "mug.fill", tint: .brown))
            #expect(bundle.icon(for: commands[0]) == TileArtwork(glyph: .svg(Self.svg), tint: .brown))
            for command in commands[1...3] {
                #expect(bundle.icon(for: command) == bundle.icon())
            }
            #expect(bundle.icon(for: commands[4]) == TileArtwork(symbol: "stop.fill", tint: .red))

            var record = ExtensionRecord()
            record.iconTint = .pink
            #expect(
                bundle.icon(for: commands[4], record: record) == TileArtwork(symbol: "stop.fill", tint: .pink)
            )
            record.iconGlyph = .symbol("leaf.fill")
            #expect(
                bundle.icon(for: commands[0], record: record) == TileArtwork(symbol: "leaf.fill", tint: .pink)
            )

            let updated = Data(String(decoding: Self.svg, as: UTF8.self).replacing("10", with: "11").utf8)
            try updated.write(to: icon)
            let replacement = try ExtensionBundle.load(at: url, origin: .store)
            #expect(replacement.icon(for: commands[0]) == TileArtwork(glyph: .svg(updated), tint: .brown))
            #expect(bundle != replacement)
        }

        @Test func customSVGImportsAsABoundedTemplateAndStaysLocal() async throws {
            let scratch = try ScratchDirectory("import-icon")
            let url = scratch.url.appending(path: "Custom icon.svg")
            try Self.svg.write(to: url)
            let data = try #require(await ExtensionIconEditor.importSVG(url))
            let mask = try #require(IconCache.cachedMask(data))
            #expect(mask.width == 128)
            #expect(mask.height == 64)
            var record = ExtensionRecord()
            record.iconGlyph = .svg(data)
            record.iconTint = .purple
            let saved = try JSONEncoder().encode(record)
            try Data(count: 65537).write(to: url)
            #expect(await ExtensionIconEditor.importSVG(url) == nil)
            try Data("<svg/>".utf8).write(to: url)
            #expect(await ExtensionIconEditor.importSVG(url) == nil)
            let restored = try JSONDecoder().decode(ExtensionRecord.self, from: saved)
            #expect(restored.values(for: [], secrets: [:]).isEmpty)
            #expect(Self.bundle.icon(record: restored) == TileArtwork(glyph: .svg(Self.svg), tint: .purple))
            let source = EntryIcon.tile(Self.bundle.icon(record: restored))
            #expect(try #require(IconCache.cached(source, fileURL: url)).isTemplate)
        }

        @Test func invisibleUnsafeAndCancelledImportsAreRejected() async throws {
            let scratch = try ScratchDirectory("bad-icon")
            let url = scratch.url.appending(path: "import.svg")
            let glyphs = [
                #"<script/><circle cx="12" cy="12" r="10"/>"#,
                #"<path d="M0 0H24V24H0Z"/>"#,
                #"<circle cx="80" cy="80" r="2"/>"#
            ]
            for glyph in glyphs {
                let document = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">\#(glyph)</svg>"#
                try Data(document.utf8).write(to: url)
                #expect(await ExtensionIconEditor.importSVG(url) == nil)
            }
            try Self.svg.write(to: url)
            let result = await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await ExtensionIconEditor.importSVG(url)
            }.value
            #expect(result == nil)
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func helloUsesOneTintForItsSymbolAndSVG() async throws {
            let hello = try ExtensionBundle.load(at: HelloBundle.url(), origin: .store)
            let compose = try #require(hello.manifest.commands.first { $0.name == "compose" })
            #expect(hello.icon() == TileArtwork(symbol: "hand.wave.fill", tint: .indigo))
            let card = hello.icon(for: compose)
            #expect(card.tint == .indigo)
            guard case .svg(let data) = card.glyph else {
                Issue.record("Compose Card should use its bundled SVG")
                return
            }
            let mask = try #require(IconCache.cachedMask(data))
            let picture = try #require(await ExtensionBundle.loadSVGMask("card.svg", in: hello.assetsURL))
            #expect(picture === mask)
            #expect(await ExtensionBundle.loadSVGMask("../card.svg", in: hello.assetsURL) == nil)
        }

        @Test func symbolNamesAndPaletteCoverTheSDK() {
            #expect(IconTint.allCases.map(\.rawValue) == ExtensionManifest.Icon.Tint.allCases.map(\.rawValue))
            #expect(ExtensionIconEditor.symbols(matching: "coffee").contains("mug.fill"))
            #expect(
                ExtensionIconEditor.symbols(matching: "  Calendar.Badge.Clock ").first
                    == "calendar.badge.clock")
            #expect(ExtensionIconEditor.symbols(matching: "not.a.real.glyph").isEmpty)
        }

        @Test func bothGlyphsFollowTheSameTheme() throws {
            func pixels(_ icon: TileArtwork, _ theme: SystemIconTheme) throws -> Data {
                let renderer = ImageRenderer(
                    content: IconTile(icon, preview: theme).frame(width: 26, height: 26))
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                return try #require(image.dataProvider?.data as Data?)
            }
            let dark = SystemIconTheme(material: .regular, shade: .dark, tint: .accent)
            let clear = SystemIconTheme(material: .clear, shade: .light, tint: .accent)
            let tinted = SystemIconTheme(material: .tinted, shade: .dark, tint: .preset(.purple))
            _ = try #require(IconCache.mask(for: Self.svg))
            for glyph in [TileArtwork.Glyph.svg(Self.svg), .symbol("mug.fill")] {
                let red = TileArtwork(glyph: glyph, tint: .red)
                let blue = TileArtwork(glyph: glyph, tint: .blue)
                #expect(try pixels(red, .standard) != pixels(blue, .standard))
                #expect(try pixels(red, dark) != pixels(blue, dark))
                #expect(try pixels(red, clear) == pixels(blue, clear))
                #expect(try pixels(red, tinted) == pixels(blue, tinted))
            }
        }

        @Test func remoteImagesRequireNetworkPermissionAndHTTPS() throws {
            let https = try #require(URL(string: "https://example.com/cover.png"))
            let http = try #require(URL(string: "http://example.com/cover.png"))
            #expect(!ExtensionDataImage.allowsDownload(https, permissions: []))
            #expect(!ExtensionDataImage.allowsDownload(https, permissions: [.fileAccess]))
            #expect(ExtensionDataImage.allowsDownload(https, permissions: [.network]))
            #expect(!ExtensionDataImage.allowsDownload(http, permissions: [.network]))
        }

        @Test func markdownImagesRespectTheBundlesNetworkPermission() async throws {
            let (url, cache) = try artworkFixture(cacheControl: "max-age=60")
            defer { ArtworkFixture.remove(url) }
            let image = try #require(MarkdownImage(tag: #"<img src="\#(url.absoluteString)" height="16">"#))
            let source = try #require(image.source(in: Self.bundle))
            #expect(await source.load(remoteImages: cache, maxPixel: 16) == nil)
            #expect(ArtworkFixture.requests(for: url) == 0)
        }

        @Test func markdownAssetsStayInsideTheBundle() async throws {
            let scratch = try ScratchDirectory("markdown-assets")
            let bundle = ExtensionBundle(
                url: scratch.url, location: scratch.url, manifest: Self.bundle.manifest, origin: .store,
                iconStamp: 0)
            try FileManager.default.createDirectory(at: bundle.assetsURL, withIntermediateDirectories: true)
            let outside = bundle.assetsURL.deletingLastPathComponent().appending(path: "outside.png")
            try Self.writePNG(width: 32, to: outside)
            try FileManager.default.copyItem(at: outside, to: bundle.assetsURL.appending(path: "inside.png"))
            let picture = try #require(MarkdownImage(tag: #"<img src="inside.png?width=16" />"#))
            let inside = try #require(picture.source(in: bundle))
            let frames = try #require(await inside.load(remoteImages: nil, maxPixel: 16))
            #expect(frames.first?.image.width == 16)
            let traversal = try #require(MarkdownImage(tag: #"<img src="../outside.png" />"#))
            let source = try #require(traversal.source(in: bundle))
            #expect(await source.load(remoteImages: nil, maxPixel: 16) == nil)
            #expect(MarkdownImage(outside, altText: nil).source(in: bundle) == nil)
        }

        @Test func remoteArtworkReusesACompletedPreviewAndKeepsVariantsSeparate() async throws {
            let (url, cache) = try artworkFixture(cacheControl: "max-age=600")
            defer { ArtworkFixture.remove(url) }

            for _ in 0..<2 {
                let frames = try #require(
                    await cache.load(
                        url, extensionID: "hello", permissions: [.network], revision: 1, maxPixel: 16,
                        animated: true))
                #expect(frames.count == 2)
            }
            #expect(ArtworkFixture.requests(for: url) == 1)
            #expect(
                await cache.load(
                    url, extensionID: "hello", permissions: [], revision: 1, maxPixel: 16, animated: true)
                    == nil)
            #expect(ArtworkFixture.requests(for: url) == 1)

            let still = try #require(
                await cache.load(
                    url, extensionID: "hello", permissions: [.network], revision: 1, maxPixel: 16,
                    animated: false
                ))
            #expect(still.count == 1)
            let larger = try #require(
                await cache.load(
                    url, extensionID: "hello", permissions: [.network], revision: 1, maxPixel: 24,
                    animated: true)
            )
            #expect(larger.first?.image.width == 24)
            #expect(
                await cache.load(
                    url, extensionID: "hello", permissions: [.network], revision: 2, maxPixel: 16,
                    animated: true)
                    != nil)
            #expect(ArtworkFixture.requests(for: url) == 4)
            #expect(
                await cache.load(
                    url, extensionID: "weather", permissions: [.network], revision: 1, maxPixel: 16,
                    animated: true)
                    != nil)
            #expect(ArtworkFixture.requests(for: url) == 5)

            cache.removeAll()
            #expect(
                await cache.load(
                    url, extensionID: "hello", permissions: [.network], revision: 1, maxPixel: 16,
                    animated: true)
                    != nil)
            #expect(ArtworkFixture.requests(for: url) == 6)
        }

        @Test(arguments: ["no-store", "no-cache", "max-age=0", "max-age=60, no-store"])
        func remoteArtworkThatRequiresAFreshRequestIsDownloadedAgain(_ cacheControl: String) async throws {
            let (url, cache) = try artworkFixture(cacheControl: cacheControl)
            defer { ArtworkFixture.remove(url) }
            for _ in 0..<2 {
                #expect(
                    await cache.load(
                        url, extensionID: "hello", permissions: [.network], revision: nil, maxPixel: 16,
                        animated: true)
                        != nil)
            }
            #expect(ArtworkFixture.requests(for: url) == 2)
        }

        @Test func aTintedSymbolUsesExtensionArtworkInMenus() {
            let cache = ExtensionDataImage.RemoteCache()
            for style in [ExtensionImageView.SymbolStyle.glyph, .control] {
                let icon = ExtensionImageView.menuIcon(
                    .symbol("clock", tint: .red), bundle: Self.bundle, session: nil, remoteImages: cache,
                    style: style, maximumSide: 14, tracksScrollVisibility: false, surfaceVisible: true)
                guard case .custom(let view) = icon else {
                    Issue.record("The menu icon lost its tint")
                    continue
                }
                #expect(NSHostingView(rootView: view(20)).fittingSize == CGSize(width: 20, height: 20))
            }
        }

        @Test func dataImageDecodingRejectsInvalidBytesAndOversizedDimensions() async throws {
            let folder = try ScratchDirectory("extension-image")
            let url = folder.url.appending(path: "preview.png")
            try Data("invalid image".utf8).write(to: url)
            #expect(await ExtensionDataImage.load("preview.png", in: folder.url, maxPixel: 64) == nil)

            try Self.writePNG(width: 4097, to: url)
            #expect(await ExtensionDataImage.load("preview.png", in: folder.url, maxPixel: 64) == nil)
        }

        @Test func dataImageDecodingSeesAnAtomicReplacementAtTheSamePath() async throws {
            let folder = try ScratchDirectory("extension-image")
            let url = folder.url.appending(path: "preview.png")
            try Self.writePNG(width: 8, to: url)
            let first = try #require(
                await ExtensionDataImage.load("preview.png", in: folder.url, maxPixel: 64)?.first)
            #expect(first.image.width == 8)

            try Self.writePNG(width: 24, to: url)
            let second = try #require(
                await ExtensionDataImage.load("preview.png", in: folder.url, maxPixel: 64)?.first)
            #expect(second.image.width == 24)

            let nested = folder.url.appending(path: "nested", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
            try Self.writePNG(width: 12, to: nested.appending(path: "preview.png"))
            #expect(
                await ExtensionDataImage.load("nested/preview.png", in: folder.url, maxPixel: 64)?.first?
                    .image
                    .width
                    == 12)
        }

        @Test func aDataImageCannotFollowSymlinksOrLeaveItsRoot() async throws {
            let folder = try ScratchDirectory("extension-image")
            let other = try ScratchDirectory("extension-other")
            let secret = other.url.appending(path: "other.png")
            try Self.writePNG(width: 8, to: secret)
            try FileManager.default.createSymbolicLink(
                at: folder.url.appending(path: "alias.png"), withDestinationURL: secret)
            try FileManager.default.createSymbolicLink(
                at: folder.url.appending(path: "alias"), withDestinationURL: other.url)
            for path in [
                "alias.png", "alias/other.png", "../\(other.url.lastPathComponent)/other.png", secret.path
            ] {
                #expect(await ExtensionDataImage.load(path, in: folder.url, maxPixel: 64) == nil)
            }
        }

        @Test func anAnimatedPreviewKeepsFrameDelaysAndAStaticPreviewUsesTheFirstFrame() async throws {
            let folder = try ScratchDirectory("extension-animation")
            try Self.gif(width: 32, height: 16, delays: [0.25, 0.5])
                .write(to: folder.url.appending(path: "preview.gif"))

            let frames = try #require(
                await ExtensionDataImage.load("preview.gif", in: folder.url, maxPixel: 16, animated: true))
            #expect(frames.map(\.duration) == [.milliseconds(250), .milliseconds(500)])
            #expect(frames.map(\.image.width) == [16, 16])
            #expect(frames.map(\.image.height) == [8, 8])

            let still = try #require(
                await ExtensionDataImage.load("preview.gif", in: folder.url, maxPixel: 16))
            #expect(still.map(\.duration) == [.zero])
        }

        @Test(arguments: [10, 20, 30, 100])
        func anAnimationAccountsForTheDecodedRowStride(_ count: Int) async throws {
            let folder = try ScratchDirectory("extension-animation-stride")
            try Self.gif(width: 320, height: 320, delays: Array(repeating: 0.1, count: count))
                .write(to: folder.url.appending(path: "square.gif"))
            let frames = try #require(
                await ExtensionDataImage.load("square.gif", in: folder.url, maxPixel: 320, animated: true))
            #expect(frames.count == count)
            #expect(Set(frames.map(\.image.width)).count == 1)
            #expect(frames.reduce(0) { $0 + $1.byteCount } <= 4 << 20)
            if count == 10 { #expect(frames.first?.image.width == 320) }
        }

        @Test func aWideAnimationUsesTheAvailableBudgetForResolution() async throws {
            let folder = try ScratchDirectory("extension-animation-landscape")
            try Self.gif(width: 320, height: 180, delays: Array(repeating: 0.1, count: 20))
                .write(to: folder.url.appending(path: "wide.gif"))
            let frames = try #require(
                await ExtensionDataImage.load("wide.gif", in: folder.url, maxPixel: 320, animated: true))
            #expect(frames.count == 20)
            #expect((frames.first?.image.width ?? 0) > 228)
            #expect(frames.reduce(0) { $0 + $1.byteCount } <= 4 << 20)
        }

        private func artworkFixture(cacheControl: String) throws -> (URL, ExtensionDataImage.RemoteCache) {
            let url = try #require(URL(string: "https://artwork.test/\(UUID()).gif"))
            let bytes = try Self.gif(width: 32, height: 16, delays: [0.25, 0.5])
            ArtworkFixture.add(url, data: bytes, cacheControl: cacheControl)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.protocolClasses = [ArtworkFixture.self]
            return (url, ExtensionDataImage.RemoteCache(session: URLSession(configuration: configuration)))
        }

        private static func gif(width: Int, height: Int, delays: [Double]) throws -> Data {
            let data = NSMutableData()
            let encoder = try #require(
                CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, delays.count, nil))
            for (index, delay) in delays.enumerated() {
                let red = CGFloat(index) / CGFloat(delays.count)
                let context = try #require(
                    CGContext(
                        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                context.setFillColor(red: red, green: 0, blue: 1 - red, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                let frame = try #require(context.makeImage())
                CGImageDestinationAddImage(
                    encoder, frame,
                    [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            }
            try #require(CGImageDestinationFinalize(encoder))
            return data as Data
        }

        private static func writePNG(width: Int, to url: URL) throws {
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            )
            let image = try #require(context.makeImage())
            let data = NSMutableData()
            let encoder = try #require(
                CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(encoder, image, nil)
            try #require(CGImageDestinationFinalize(encoder))
            try (data as Data).write(to: url, options: .atomic)
        }
    }
}

private final class ArtworkFixture: URLProtocol {
    private struct Response: Sendable {
        let data: Data
        let cacheControl: String
        var requests = 0
    }

    private static let responses = Mutex<[URL: Response]>([:])

    static func add(_ url: URL, data: Data, cacheControl: String) {
        responses.withLock { $0[url] = Response(data: data, cacheControl: cacheControl) }
    }

    static func remove(_ url: URL) {
        responses.withLock { $0[url] = nil }
    }

    static func requests(for url: URL) -> Int {
        responses.withLock { $0[url]?.requests ?? 0 }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        request.url?.host() == "artwork.test"
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let fixture = Self.responses.withLock { responses in
            responses[url]?.requests += 1
            return responses[url]
        }
        guard let fixture,
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil,
                headerFields: ["Content-Type": "image/gif", "Cache-Control": fixture.cacheControl])
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: fixture.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
