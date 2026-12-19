import AppKit
import SwiftUI

@MainActor
final class MountedView {
    let hosting: NSView
    let window: NSWindow

    init(_ view: some View, height: CGFloat) {
        hosting = NSHostingView(rootView: view)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: height),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        render()
    }

    isolated deinit {
        window.close()
    }

    /// Lays the host out, which is where SwiftUI applies a changed binding to its AppKit view.
    func render() {
        hosting.layoutSubtreeIfNeeded()
    }

    func views<T: NSView>(ofType type: T.Type, in view: NSView? = nil) -> [T] {
        let view = view ?? hosting
        if let match = view as? T { return [match] }
        return view.subviews.flatMap { views(ofType: type, in: $0) }
    }

    func inkBounds() -> CGRect {
        guard let image = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return .null }
        hosting.cacheDisplay(in: hosting.bounds, to: image)
        var result = CGRect.null
        for y in 0..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                    color.alphaComponent > 0.2, color.redComponent > 0.2
                {
                    result = result.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return result
    }
}
