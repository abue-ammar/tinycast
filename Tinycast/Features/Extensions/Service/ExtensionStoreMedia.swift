import CryptoKit
import Foundation
import ImageIO

/// Every cached or downloaded byte must match the content address in the signed listing.
nonisolated struct ExtensionStoreMedia {
    enum Kind: Sendable {
        case glyph, screenshot(Int), readme, changelog

        var slot: String {
            switch self {
            case .glyph: "glyph"
            case .screenshot(let index): "screenshot-\(index)"
            case .readme: "readme"
            case .changelog: "changelog"
            }
        }

        var suffix: String {
            switch self {
            case .glyph, .screenshot: ".png"
            case .readme, .changelog: ".md"
            }
        }
    }

    let id: String
    let path: String
    let kind: Kind

    @concurrent func load(
        cache: URL = AppPaths.caches().appending(path: "ExtensionStore"),
        fetch: ExtensionIndexStore.Fetch = ExtensionCatalogHTTP.fetch
    ) async throws -> Data {
        try Task.checkCancellation()
        let hash = path.dropFirst("media/".count).prefix(64)
        guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit && $0.isASCII }),
            path == "media/\(hash)\(kind.suffix)",
            let url = URL(string: "https://extensions.tinycast.dev/" + path)
        else { throw URLError(.badURL) }

        let limit = 1024 * 1024

        // Bound each listing to one cached file per asset, even across releases.
        let key = Self.digest(Data(id.utf8))
        let file = cache.appending(path: "\(key)-\(kind.slot)")
        if let bytes = try? Data(contentsOf: file, options: .mappedIfSafe), bytes.count <= limit,
            Self.digest(bytes) == hash
        {
            return bytes
        }
        let (bytes, response) = try await fetch(URLRequest(url: url, timeoutInterval: 20), limit)
        try Task.checkCancellation()
        guard response.url == url, response.statusCode == 200, bytes.count <= limit,
            Self.digest(bytes) == hash
        else { throw URLError(.badServerResponse) }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? bytes.write(to: file, options: .atomic)
        return bytes
    }

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    static func document(
        _ blocks: [MarkdownBlock], for entry: ExtensionIndexFile.Entry, latestOnly: Bool = false
    ) -> [MarkdownBlock] {
        var body = blocks[...]
        if case .heading(1, let title) = body.first,
            [entry.name, "README", "Changelog", "Change Log"].contains(where: {
                title.localizedCaseInsensitiveCompare($0) == .orderedSame
            })
        {
            body = body.dropFirst()
        }
        if case .paragraph(let text) = body.first, text == entry.description { body = body.dropFirst() }
        if latestOnly, case .heading(let level, _) = body.first {
            body = body.dropFirst().prefix { block in
                if case .heading(let next, _) = block { return next > level }
                return true
            }
        }
        return Array(body)
    }

    @concurrent func markdown() async throws -> MarkdownBlock.Document {
        let bytes = try await load()
        try Task.checkCancellation()
        guard let text = String(data: bytes, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        return MarkdownBlock.Document(text, reflow: true)
    }

    @concurrent func screenshot(fullSize: Bool) async throws -> CGImage {
        let bytes = try await load()
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: fullSize ? 2000 : 800
        ]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw URLError(.cannotDecodeContentData) }
        return image
    }
}
