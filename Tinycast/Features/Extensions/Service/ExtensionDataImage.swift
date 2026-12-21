import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

nonisolated enum ExtensionDataImage {
    enum Source: Equatable, Sendable {
        case file(String, root: URL)
        case remote(URL, extensionID: String, permissions: [ExtensionPermission])

        @MainActor
        func load(
            remoteImages: RemoteCache?, maxPixel: Int, revision: Int? = nil, animated: Bool = false
        ) async -> [Frame]? {
            switch self {
            case .file(let path, let root):
                await ExtensionDataImage.load(path, in: root, maxPixel: maxPixel, animated: animated)
            case .remote(let url, let extensionID, let permissions):
                await remoteImages?.load(
                    url, extensionID: extensionID, permissions: permissions, revision: revision,
                    maxPixel: maxPixel, animated: animated)
            }
        }
    }

    struct Frame: Sendable {
        let image: CGImage
        let duration: Duration

        var byteCount: Int { image.bytesPerRow * image.height }
    }

    private struct RemotePreview: Sendable {
        let frames: [Frame]
        let expiresAt: ContinuousClock.Instant?
    }

    private static let maximumBytes = 8 << 20
    private static let maximumSide = 4096
    private static let maximumPixels = 4 << 20
    private static let maximumThumbnailSide = 512
    private static let maximumAnimationBytes = 4 << 20
    private static let maximumAnimationFrames = 160
    private static let thumbnailQueue = DispatchQueue(label: "com.abueammar.tinycast.extensions.images")
    private static let formats = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, UTType.webP.identifier
    ]
    private static let invalidImage = ExtensionWire.HostCallError.failure(
        message: "Use a complete image within Tinycast's size limits.")
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    @concurrent static func load(
        _ path: String, in root: URL, maxPixel: Int, animated: Bool = false
    ) async -> [Frame]? {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                thumbnailQueue.async {
                    continuation.resume(
                        returning: try? frames(
                            at: path, in: root, maxPixel: maxPixel, animated: animated,
                            cancellation: cancellation))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    @concurrent private static func download(
        _ url: URL, maxPixel: Int, animated: Bool, session: URLSession
    ) async -> RemotePreview? {
        let cancellation = Cancellation()
        let (images, output) = AsyncStream.makeStream(
            of: RemotePreview.self, bufferingPolicy: .bufferingNewest(1))
        let task = session.downloadTask(with: url)
        task.delegate = ImageDownload(output: output) { file in
            try? frames(
                at: file.lastPathComponent, in: file.deletingLastPathComponent(),
                maxPixel: maxPixel, animated: animated, cancellation: cancellation)
        }
        return await withTaskCancellationHandler {
            task.resume()
            var iterator = images.makeAsyncIterator()
            return await iterator.next()
        } onCancel: {
            cancellation.cancel()
            task.cancel()
        }
    }

    private static func previewExpiry(_ response: HTTPURLResponse) -> ContinuousClock.Instant? {
        let directives = response.value(forHTTPHeaderField: "Cache-Control")?.lowercased() ?? ""
        var freshness: TimeInterval = 60
        for directive in directives.split(separator: ",") {
            let pair = directive.split(separator: "=", maxSplits: 1)
            switch pair.first?.trimmingCharacters(in: .whitespaces) {
            case "no-cache", "no-store":
                return nil
            case "max-age":
                let value = pair.dropFirst().first?.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                guard let value, let seconds = TimeInterval(value), seconds.isFinite, seconds >= 0 else {
                    return nil
                }
                freshness = seconds
            default:
                break
            }
        }
        let age = response.value(forHTTPHeaderField: "Age").flatMap(TimeInterval.init) ?? 0
        let lifetime = min(60, freshness - max(0, age))
        return lifetime > 0 ? .now + .seconds(lifetime) : nil
    }

    static func allowsDownload(_ url: URL, permissions: [ExtensionPermission]) -> Bool {
        permissions.contains(.network) && isValidDownloadURL(url)
    }

    private static func isValidDownloadURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host()?.isEmpty == false && url.user() == nil
            && url.password() == nil
    }

    private final class ImageDownload: NSObject, URLSessionDownloadDelegate, Sendable {
        private let output: AsyncStream<RemotePreview>.Continuation
        private let decode: @Sendable (URL) -> [Frame]?

        init(
            output: AsyncStream<RemotePreview>.Continuation, decode: @escaping @Sendable (URL) -> [Frame]?
        ) {
            self.output = output
            self.decode = decode
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(request.url.map(isValidDownloadURL) == true ? request : nil)
        }

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
        ) {
            if max(totalBytesWritten, totalBytesExpectedToWrite) > Int64(maximumBytes) {
                downloadTask.cancel()
            }
        }

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
        ) {
            guard let response = downloadTask.response as? HTTPURLResponse,
                (200..<300).contains(response.statusCode), let images = decode(location)
            else { return }
            output.yield(RemotePreview(frames: images, expiresAt: previewExpiry(response)))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?)
        {
            output.finish()
        }
    }

    private static func frames(
        at path: String, in root: URL, maxPixel: Int, animated: Bool, cancellation: Cancellation
    ) throws -> [Frame] {
        guard !cancellation.isCancelled else { throw CancellationError() }
        let data = try ExtensionStagedFile.read(path, in: root, maximumBytes: maximumBytes)
        let source = try source(for: data)
        guard !cancellation.isCancelled else { throw CancellationError() }
        if animated, let frames = try animation(in: source, maxPixel: maxPixel, cancellation: cancellation) {
            return frames
        }
        return [Frame(image: try thumbnail(in: source, at: 0, maxPixel: maxPixel), duration: .zero)]
    }

    private static func animation(
        in source: CGImageSource, maxPixel: Int, cancellation: Cancellation
    ) throws -> [Frame]? {
        let count = CGImageSourceGetCount(source)
        guard (2...maximumAnimationFrames).contains(count) else { return nil }
        let keys: (dictionary: CFString, unclampedDelay: CFString, delay: CFString)
        switch CGImageSourceGetType(source) as String? {
        case UTType.gif.identifier:
            keys = (
                kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime,
                kCGImagePropertyGIFDelayTime
            )
        case UTType.png.identifier:
            keys = (
                kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime,
                kCGImagePropertyAPNGDelayTime
            )
        case UTType.webP.identifier:
            keys = (
                kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime,
                kCGImagePropertyWebPDelayTime
            )
        default: return nil
        }
        guard
            let first = try fittedFirstFrame(
                in: source, maxPixel: maxPixel, byteLimit: maximumAnimationBytes / count,
                cancellation: cancellation)
        else { return nil }
        var frames: [Frame] = []
        frames.reserveCapacity(count)
        var bytes = 0
        for index in 0..<count {
            guard !cancellation.isCancelled else { throw CancellationError() }
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                fits(properties, width: kCGImagePropertyPixelWidth, height: kCGImagePropertyPixelHeight),
                let image = index == 0
                    ? first.image : try? thumbnail(in: source, at: index, maxPixel: first.edge)
            else { return nil }
            let timing = properties[keys.dictionary] as? [CFString: Any]
            let delay = timing?[keys.unclampedDelay] as? Double ?? timing?[keys.delay] as? Double ?? 0.1
            let seconds = delay.isFinite ? min(max(delay, 0.04), 60) : 0.1
            let frame = Frame(image: image, duration: .seconds(seconds))
            bytes += frame.byteCount
            guard bytes <= maximumAnimationBytes else { return nil }
            frames.append(frame)
        }
        return frames
    }

    private static func fittedFirstFrame(
        in source: CGImageSource, maxPixel: Int, byteLimit: Int, cancellation: Cancellation
    ) throws -> (image: CGImage, edge: Int)? {
        var edge = max(1, min(maximumThumbnailSide, maxPixel))
        while true {
            guard !cancellation.isCancelled else { throw CancellationError() }
            guard let image = try? thumbnail(in: source, at: 0, maxPixel: edge) else { return nil }
            let bytes = image.bytesPerRow * image.height
            if bytes <= byteLimit { return (image, edge) }
            guard edge > 1 else { return nil }
            let longestSide = max(image.width, image.height)
            let scale = sqrt(Double(byteLimit) / Double(bytes))
            edge = max(1, min(edge - 1, Int(Double(longestSide) * scale)))
        }
    }

    static func decodeThumbnail(_ file: Int32, size: off_t, maxPixel: Int) throws -> CGImage {
        let data = try ExtensionStagedFile.read(file, size: size, maximumBytes: maximumBytes)
        return try thumbnail(in: source(for: data), at: 0, maxPixel: maxPixel)
    }

    private static func thumbnail(in source: CGImageSource, at index: Int, maxPixel: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(maximumThumbnailSide, maxPixel))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, index) == .statusComplete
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
            formats.contains(type as String) || (allowsTIFF && type == UTType.tiff.identifier as CFString),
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
        private let flag = Mutex(false)
        var isCancelled: Bool { flag.withLock { $0 } }

        func cancel() { flag.withLock { $0 = true } }
    }
}

extension ExtensionDataImage {
    @MainActor
    final class RemoteCache {
        private final class Entry {
            let frames: [Frame]
            let expiresAt: ContinuousClock.Instant

            init(frames: [Frame], expiresAt: ContinuousClock.Instant) {
                self.frames = frames
                self.expiresAt = expiresAt
            }
        }

        private let session: URLSession?
        private let cache = NSCache<NSString, Entry>()
        private var generation = 0

        init(session: URLSession? = nil) {
            self.session = session
            cache.totalCostLimit = 16 << 20
            cache.countLimit = 64
        }

        func removeAll() {
            generation += 1
            cache.removeAllObjects()
        }

        func load(
            _ url: URL, extensionID: String, permissions: [ExtensionPermission], revision: Int?,
            maxPixel: Int, animated: Bool
        ) async -> [Frame]? {
            guard allowsDownload(url, permissions: permissions), !Task.isCancelled else { return nil }
            let maxPixel = max(1, min(maximumThumbnailSide, maxPixel))
            let stamp = revision.map(String.init) ?? ""
            let key = "\(extensionID):\(maxPixel):\(animated):\(stamp):\(url.absoluteString)" as NSString
            if let entry = cache.object(forKey: key) {
                if entry.expiresAt > .now { return entry.frames }
                cache.removeObject(forKey: key)
            }
            let generation = generation
            let session = session ?? ExtensionDataImage.session
            guard let preview = await download(url, maxPixel: maxPixel, animated: animated, session: session),
                !Task.isCancelled
            else { return nil }
            if generation == self.generation, let expiresAt = preview.expiresAt, expiresAt > .now {
                cache.setObject(
                    Entry(frames: preview.frames, expiresAt: expiresAt),
                    forKey: key, cost: preview.frames.reduce(0) { $0 + $1.byteCount })
            }
            return preview.frames
        }
    }
}

extension MarkdownImage {
    func source(in bundle: ExtensionBundle?) -> ExtensionDataImage.Source? {
        guard let bundle else { return nil }
        if url.scheme?.lowercased() == "https" {
            return .remote(url, extensionID: bundle.id, permissions: bundle.manifest.permissions)
        }
        guard url.scheme == nil, url.host() == nil else { return nil }
        return .file(url.path(percentEncoded: false), root: bundle.assetsURL)
    }
}
