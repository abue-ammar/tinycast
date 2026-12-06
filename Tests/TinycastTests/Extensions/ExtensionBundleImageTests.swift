import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Tinycast

@MainActor
struct ExtensionBundleImageTests {
    private static let bundle = ExtensionBundle(
        url: URL(filePath: "/nonexistent/hello.tcext"), location: URL(filePath: "/nonexistent/hello.tcext"),
        manifest: ExtensionManifest(
            id: "hello", name: "Hello", version: "1.0.0", description: "A test extension.",
            author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
            icon: "assets/icon.png", permissions: [], preferences: [],
            commands: [ExtensionManifest.Command(name: "clock", title: "Clock", mode: .menuBar)]),
        origin: .store, iconStamp: 0)

    @Test func anUntintedSymbolStaysATemplateFittedToTheSide() throws {
        let image = try #require(Self.bundle.nsImage(.symbol("clock"), side: 16))
        #expect(image.isTemplate)
        #expect(max(image.size.width, image.size.height) == 16)
    }

    @Test func aSymbolTintedPrimaryStaysATemplate() throws {
        #expect(try #require(Self.bundle.nsImage(.symbol("clock", tint: .primary), side: 16)).isTemplate)
    }

    @Test func aColouredSymbolIsNoTemplate() throws {
        #expect(try !#require(Self.bundle.nsImage(.symbol("clock", tint: .red), side: 16)).isTemplate)
    }

    @Test func aMaskedUntintedSymbolStaysATemplate() throws {
        let masked = ExtensionUI.Image(.symbol("clock"), mask: .circle)
        #expect(try #require(Self.bundle.nsImage(masked, side: 16)).isTemplate)
    }

    @Test func aMissingPictureIsNoImage() {
        #expect(Self.bundle.nsImage(.asset("missing.png"), side: 16) == nil)
    }

    @Test func remoteImagesRequireNetworkPermissionAndHTTPS() throws {
        let https = try #require(URL(string: "https://example.com/cover.png"))
        let http = try #require(URL(string: "http://example.com/cover.png"))
        #expect(!ExtensionDataImage.allowsDownload(https, permissions: []))
        #expect(!ExtensionDataImage.allowsDownload(https, permissions: [.fileAccess]))
        #expect(ExtensionDataImage.allowsDownload(https, permissions: [.network]))
        #expect(!ExtensionDataImage.allowsDownload(http, permissions: [.network]))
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
            await ExtensionDataImage.load("nested/preview.png", in: folder.url, maxPixel: 64)?.first?.image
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
        let url = folder.url.appending(path: "preview.gif")
        let encoder = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 2, nil))
        for (red, delay) in [(1.0, 0.25), (0.0, 0.5)] {
            let context = try #require(
                CGContext(
                    data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(red: red, green: 0, blue: 1 - red, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
            let frame = try #require(context.makeImage())
            CGImageDestinationAddImage(
                encoder, frame,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        try #require(CGImageDestinationFinalize(encoder))

        let frames = try #require(
            await ExtensionDataImage.load("preview.gif", in: folder.url, maxPixel: 16, animated: true))
        #expect(frames.map(\.duration) == [.milliseconds(250), .milliseconds(500)])
        #expect(frames.map(\.image.width) == [16, 16])
        #expect(frames.map(\.image.height) == [8, 8])

        let still = try #require(await ExtensionDataImage.load("preview.gif", in: folder.url, maxPixel: 16))
        #expect(still.map(\.duration) == [.zero])
    }

    private static func writePNG(width: Int, to url: URL) throws {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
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
