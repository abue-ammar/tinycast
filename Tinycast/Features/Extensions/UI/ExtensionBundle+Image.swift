import AppKit

extension ExtensionBundle {
    /// Fitted into `side` points. An untinted symbol stays a template, so the menu bar colours it.
    func nsImage(_ image: ExtensionUI.Image, side: CGFloat) -> NSImage? {
        guard let picture = picture(image.source) else { return nil }
        let size = Self.fitted(picture.size, into: side)
        picture.size = size
        let tint = image.tint.flatMap(\.nsColor)
        guard tint != nil || image.mask != nil else { return picture }
        guard image.tint != .primary || image.mask != nil else {
            picture.isTemplate = true
            return picture
        }
        let drawn = NSImage(size: size, flipped: false) { rect in
            Self.clip(rect, to: image.mask).addClip()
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

    private func picture(_ source: ExtensionUI.Image.Source) -> NSImage? {
        switch source {
        case .symbol(let name):
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(textStyle: .body))
        case .asset(let path): NSImage(contentsOf: assetsURL.appending(path: path))
        case .dataFile(let path):
            (try? ExtensionDataImage.decodeThumbnail(path, in: dataFolder, maxPixel: 64)).map {
                NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
            }
        case .deferred, .remote: nil
        case .fileIcon(let path): NSWorkspace.shared.icon(forFile: path)
        }
    }

    private static func fitted(_ size: NSSize, into side: CGFloat) -> NSSize {
        guard size.width > 0, size.height > 0 else { return NSSize(width: side, height: side) }
        let scale = side / max(size.width, size.height)
        return NSSize(width: size.width * scale, height: size.height * scale)
    }

    private static func clip(_ rect: NSRect, to mask: ExtensionUI.Image.Mask?) -> NSBezierPath {
        switch mask {
        case .circle: NSBezierPath(ovalIn: rect)
        case .roundedRectangle:
            NSBezierPath(roundedRect: rect, xRadius: rect.width / 5, yRadius: rect.height / 5)
        case nil: NSBezierPath(rect: rect)
        }
    }
}
