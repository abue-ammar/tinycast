import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Tinycast

#if SWIFT_PACKAGE
    @testable import ClipboardTextHelper
#endif

extension ClipboardSuite {
    @MainActor
    @Suite("Text")
    struct ClipboardTextTests {
        let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("clipboard-text")
        }

        // MARK: Extraction

        @Test func imageTextIsRecognized() async throws {
            let url = try Self.receipt(in: scratch)
            let text = try await ClipboardTextExtractor.extract(at: url, isPDF: false)
            #expect(text.localizedCaseInsensitiveContains("ALPINE RECEIPT 7391"))
        }

        @Test func pdfKeepsEmbeddedTextAndRecognizesScannedPages() async throws {
            let url = scratch.url.appending(path: "mixed.pdf")
            try Self.writePDF(to: url, text: "EMBEDDED INVOICE 4826", scan: Self.receiptCanvas().image())
            let text = try await ClipboardTextExtractor.extract(at: url, isPDF: true)
            #expect(text.contains("EMBEDDED INVOICE 4826"))
            #expect(text.contains("7391"))
            #expect(text.utf8.count <= ClipboardTextExtractor.maximumTextBytes)
        }

        @Test func smallTextSurvivesTallScreenshotDownsampling() async throws {
            let canvas = try Canvas(width: 2000, height: 5000)
            canvas.draw("ALPINE RECEIPT 7391")
            let url = try canvas.writePNG(to: scratch.url.appending(path: "tall.png"))
            let text = try await ClipboardTextExtractor.extract(at: url, isPDF: false)
            #expect(text.contains("7391"))
        }

        @Test func aLineWhereTwoStripsOverlapIsReadOnce() async throws {
            let canvas = try Canvas(width: 1170, height: 2532)
            canvas.draw("OVERLAP LINE 5150", at: CGPoint(x: 40, y: 600))
            let url = try canvas.writePNG(to: scratch.url.appending(path: "phone.png"))
            let text = try await ClipboardTextExtractor.extract(at: url, isPDF: false)
            #expect(text.components(separatedBy: "5150").count == 2)
        }

        @Test func aLineWiderThanTheStripLimitStaysWhole() async throws {
            let canvas = try Canvas(width: 3456, height: 2234)
            canvas.draw(
                "FIRSTWORD alpha bravo charlie delta echo foxtrot golf hotel india juliet LASTWORD", size: 76)
            let url = try canvas.writePNG(to: scratch.url.appending(path: "wide.png"))
            let text = try await ClipboardTextExtractor.extract(at: url, isPDF: false)
            #expect(
                text.split(separator: "\n").contains { $0.contains("FIRSTWORD") && $0.contains("LASTWORD") })
        }

        @Test func aDeletedFileCompletesEmpty() async throws {
            let text = try await ClipboardTextExtractor.extract(
                at: scratch.url.appending(path: "missing.pdf"), isPDF: true)
            #expect(text.isEmpty)
        }

        @Test func anUnreadableFileThrowsSoItIsRetried() async throws {
            let locked = scratch.url.appending(path: "locked", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
            try Data().write(to: locked.appending(path: "scan.png"))
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }

            let error = await #expect(throws: CocoaError.self) {
                try await ClipboardTextExtractor.extract(at: locked.appending(path: "scan.png"), isPDF: false)
            }
            #expect(error?.code == .fileReadNoPermission)
        }

        @Test func cancelledExtractionThrows() async throws {
            let url = try Self.receipt(in: scratch)
            let extraction = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await ClipboardTextExtractor.extract(at: url, isPDF: false)
            }
            await #expect(throws: CancellationError.self) { try await extraction.value }
        }

        // MARK: Fixtures

        struct Canvas {
            let context: CGContext

            init(width: Int, height: Int) throws {
                context = try #require(
                    CGContext(
                        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }

            func draw(_ text: String, at origin: CGPoint = CGPoint(x: 40, y: 150), size: CGFloat = 48) {
                Self.draw(text, in: context, at: origin, size: size)
            }

            func image() throws -> CGImage {
                try #require(context.makeImage())
            }

            func writePNG(to url: URL) throws -> URL {
                let destination = try #require(
                    CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
                CGImageDestinationAddImage(destination, try image(), nil)
                try #require(CGImageDestinationFinalize(destination))
                return url
            }

            static func draw(_ text: String, in context: CGContext, at origin: CGPoint, size: CGFloat) {
                let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
                let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(string: text, attributes: attributes))
                context.textPosition = origin
                CTLineDraw(line, context)
            }
        }

        static func receiptCanvas() throws -> Canvas {
            let canvas = try Canvas(width: 1000, height: 300)
            canvas.draw("ALPINE RECEIPT 7391")
            return canvas
        }

        static func receipt(in scratch: ScratchDirectory) throws -> URL {
            try receiptCanvas().writePNG(to: scratch.url.appending(path: "scan.png"))
        }

        static func writePDF(to url: URL, text: String, scan: CGImage) throws {
            var box = CGRect(x: 0, y: 0, width: 1000, height: 300)
            let consumer = try #require(CGDataConsumer(url: url as CFURL))
            let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
            context.beginPDFPage(nil)
            Canvas.draw(text, in: context, at: CGPoint(x: 40, y: 150), size: 48)
            context.endPDFPage()
            context.beginPDFPage(nil)
            context.draw(scan, in: box)
            context.endPDFPage()
            context.closePDF()
        }

        // MARK: Search

        static func settledSearch(
            _ query: String, filter: ClipboardFilter, in store: ClipboardStore
        ) async -> [ClipboardItem] {
            _ = store.search(query, filter: filter)
            await store.textSearchTask?.value
            return store.search(query, filter: filter)
        }
    }
}
