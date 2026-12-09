import AppKit

extension ExtensionBundle {
    /// Fitted into the menu slot. An untinted symbol stays a template, so the menu bar colours it.
    @MainActor static func nsImage(
        _ image: ExtensionUI.Image, side: CGFloat, thumbnail: CGImage? = nil
    ) -> NSImage? {
        guard let picture = picture(image.source, thumbnail: thumbnail) else { return nil }
        let size = fitted(picture.size, into: side)
        picture.size = size
        let tint = image.tint.flatMap(\.nsColor)
        guard tint != nil || image.mask != nil else { return picture }
        guard image.tint != .primary || image.mask != nil else {
            picture.isTemplate = true
            return picture
        }
        let drawn = NSImage(size: size, flipped: false) { rect in
            clip(rect, to: image.mask).addClip()
            picture.draw(in: rect)
            if let tint {
                tint.set()
                rect.fill(using: .sourceAtop)
            }
            return true
        }
        drawn.isTemplate = tint == nil && picture.isTemplate
        return drawn
    }

    @MainActor private static func picture(
        _ source: ExtensionUI.Image.Source, thumbnail: CGImage?
    ) -> NSImage? {
        switch source {
        case .symbol(let name):
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(textStyle: .body))
        case .asset, .dataFile:
            thumbnail.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        case .deferred, .remote: nil
        case .fileIcon(let path): NSWorkspace.shared.icon(forFile: path)
        }
    }

    private static func fitted(_ size: NSSize, into side: CGFloat) -> NSSize {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return NSSize(width: side, height: side)
        }
        let longest = max(size.width, size.height)
        return NSSize(width: side * (size.width / longest), height: side * (size.height / longest))
    }

    private static func clip(_ rect: NSRect, to mask: ExtensionUI.Image.Mask?) -> NSBezierPath {
        switch mask {
        case .circle: NSBezierPath(ovalIn: rect)
        case .roundedRectangle:
            NSBezierPath(roundedRect: rect, xRadius: rect.width / 5, yRadius: rect.height / 5)
        case nil: NSBezierPath(rect: rect)
        }
    }

    nonisolated enum MenuArtwork {
        enum Source: Hashable, Sendable {
            case asset(String)
            case dataFile(String)

            init?(_ image: ExtensionUI.Image?) {
                switch image?.source {
                case .asset(let path): self = .asset(path)
                case .dataFile(let path): self = .dataFile(path)
                default: return nil
                }
            }
        }

        private struct Stamp: Equatable, Sendable {
            let device: dev_t
            let inode: ino_t
            let modifiedSeconds: Int
            let modifiedNanoseconds: Int
            let changedSeconds: Int
            let changedNanoseconds: Int

            init(_ info: stat) {
                device = info.st_dev
                inode = info.st_ino
                modifiedSeconds = info.st_mtimespec.tv_sec
                modifiedNanoseconds = info.st_mtimespec.tv_nsec
                changedSeconds = info.st_ctimespec.tv_sec
                changedNanoseconds = info.st_ctimespec.tv_nsec
            }
        }

        struct Thumbnail: Sendable {
            private let stamp: Stamp
            let image: CGImage?

            fileprivate init(_ info: stat, reusing previous: Self?, decode: () -> CGImage?) {
                stamp = Stamp(info)
                image = previous?.stamp == stamp ? previous?.image : decode()
            }
        }

        private static let maxPixel = 64

        static func sources(in snapshot: ExtensionUI.MenuBar?) -> Set<Source> {
            guard let snapshot else { return [] }
            var sources: Set<Source> = []
            if let source = Source(snapshot.image) { sources.insert(source) }
            collect(sources: &sources, in: snapshot.sections)
            return sources
        }

        private static func collect(
            sources: inout Set<Source>, in sections: [ExtensionUI.MenuBar.Section]
        ) {
            for section in sections {
                for item in section.items {
                    if let source = Source(item.image) { sources.insert(source) }
                    switch item.kind {
                    case .submenu(let children):
                        collect(sources: &sources, in: children)
                    case .action(_, _, let alternate, _):
                        if let source = Source(alternate?.image) { sources.insert(source) }
                    case .label:
                        break
                    }
                }
            }
        }

        @concurrent static func prepare(
            _ sources: Set<Source>, in bundle: ExtensionBundle, dataFolder: URL?,
            reusing previous: [Source: Thumbnail]
        ) async -> [Source: Thumbnail] {
            let assets = bundle.assetsURL
            let dataFolder = dataFolder ?? bundle.dataFolder
            var thumbnails: [Source: Thumbnail] = [:]
            thumbnails.reserveCapacity(sources.count)
            for source in sources {
                guard !Task.isCancelled else { break }
                thumbnails[source] = autoreleasepool {
                    switch source {
                    case .asset(let path):
                        let url = assets.appending(path: path)
                        var info = stat()
                        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
                        return Thumbnail(info, reusing: previous[source]) { assetThumbnail(url) }
                    case .dataFile(let path):
                        return try? ExtensionStagedFile.withFile(path, in: dataFolder) { file, info in
                            Thumbnail(info, reusing: previous[source]) {
                                try? ExtensionDataImage.decodeThumbnail(
                                    file, size: info.st_size, maxPixel: maxPixel)
                            }
                        }
                    }
                }
            }
            return thumbnails
        }

        private static func assetThumbnail(_ url: URL) -> CGImage? {
            guard let picture = NSImage(contentsOf: url) else { return nil }
            let size = fitted(picture.size, into: CGFloat(maxPixel))
            let width = max(1, Int(size.width.rounded()))
            let height = max(1, Int(size.height.rounded()))
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            picture.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }
    }
}
