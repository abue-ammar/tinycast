import AppKit
import Testing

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
}
