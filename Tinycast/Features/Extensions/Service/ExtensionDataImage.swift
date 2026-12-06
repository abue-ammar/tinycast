import ImageIO
import Synchronization
import UniformTypeIdentifiers

nonisolated enum ExtensionDataImage {
    private static let maximumBytes = 8 << 20
    private static let maximumSide = 4096
    private static let maximumPixels = 4 << 20
    private static let thumbnailQueue = DispatchQueue(label: "com.abueammar.tinycast.extensions.images")
    private static let formats = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, UTType.webP.identifier
    ]
    private static let invalidImage = ExtensionWire.HostCallError.failure(
        message: "Use a complete image within Tinycast's size limits.")

    @concurrent static func thumbnail(_ path: String, in root: URL, maxPixel: Int) async -> CGImage? {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                thumbnailQueue.async {
                    guard !cancellation.flag.withLock({ $0 }) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: try? decodeThumbnail(path, in: root, maxPixel: maxPixel))
                }
            }
        } onCancel: {
            cancellation.flag.withLock { $0 = true }
        }
    }

    static func decodeThumbnail(_ path: String, in root: URL, maxPixel: Int) throws -> CGImage {
        let data = try ExtensionStagedFile.read(path, in: root, maximumBytes: maximumBytes)
        let source = try source(for: data)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(512, maxPixel))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw invalidImage }
        return image
    }

    @concurrent static func png(_ path: String, in root: URL) async throws -> Data {
        try Task.checkCancellation()
        let data = try ExtensionStagedFile.read(path, in: root, maximumBytes: maximumBytes)
        let source = try source(for: data)
        guard CGImageSourceGetType(source) == UTType.png.identifier as CFString,
            CGImageSourceGetCount(source) == 1,
            CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw invalidImage }
        return data
    }

    static func source(for data: Data, allowsTIFF: Bool = false) throws -> CGImageSource {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source),
            (formats.contains(type as String) || (allowsTIFF && type == UTType.tiff.identifier as CFString)),
            CGImageSourceGetStatus(source) == .statusComplete,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            Self.fits(properties, width: kCGImagePropertyPixelWidth, height: kCGImagePropertyPixelHeight)
        else { throw invalidImage }

        switch type as String {
        case UTType.gif.identifier:
            try checkCanvas(
                source, dictionary: kCGImagePropertyGIFDictionary,
                width: kCGImagePropertyGIFCanvasPixelWidth, height: kCGImagePropertyGIFCanvasPixelHeight)
        case UTType.png.identifier:
            try checkCanvas(
                source, dictionary: kCGImagePropertyPNGDictionary,
                width: kCGImagePropertyAPNGCanvasPixelWidth, height: kCGImagePropertyAPNGCanvasPixelHeight)
        case UTType.webP.identifier:
            try checkCanvas(
                source, dictionary: kCGImagePropertyWebPDictionary,
                width: kCGImagePropertyWebPCanvasPixelWidth, height: kCGImagePropertyWebPCanvasPixelHeight)
        default:
            break
        }
        return source
    }

    private static func checkCanvas(
        _ source: CGImageSource, dictionary: CFString, width: CFString, height: CFString
    ) throws {
        guard let properties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any],
            let canvas = properties[dictionary] as? [CFString: Any],
            canvas[width] != nil || canvas[height] != nil
        else { return }
        guard fits(canvas, width: width, height: height) else { throw invalidImage }
    }

    private static func fits(_ properties: [CFString: Any], width: CFString, height: CFString) -> Bool {
        guard let width = properties[width] as? Int, let height = properties[height] as? Int,
            (1...maximumSide).contains(width), (1...maximumSide).contains(height)
        else { return false }
        return width * height <= maximumPixels
    }

    private final class Cancellation: Sendable {
        let flag = Mutex(false)
    }
}
