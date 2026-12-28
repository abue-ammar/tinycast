import SwiftUI

extension EnvironmentValues {
    @Entry var extensionTileTint: IconTint?
    @Entry var extensionMediaVisible = true
    @Entry var extensionRemoteImages: ExtensionDataImage.RemoteCache?
}

struct ExtensionImageView: View {
    enum SymbolStyle {
        case tile, result, glyph, control
    }

    @Environment(\.extensionTileTint) private var tileTint
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: ExtensionUI.Image
    let bundle: ExtensionBundle?
    let size: CGSize
    let symbolStyle: SymbolStyle
    var contentMode: ContentMode = .fit
    var showsPlaceholder = false
    var loadImage: ((String) async -> String?)?
    var tracksScrollVisibility = true

    private var side: CGFloat { min(size.width, size.height) }

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .clipShape(clip)
    }

    @ViewBuilder
    private var content: some View {
        switch image.source(for: colorScheme) {
        case .symbol(let name):
            symbol(name)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: image.altText ?? ""))
                .accessibilityAddTraits(.isImage)
                .accessibilityHidden(image.altText == nil)
        case .asset(let path):
            if let bundle {
                if path.hasSuffix(".svg") {
                    picture(.svg(path, root: bundle.assetsURL))
                } else if image.animated == true {
                    picture(.media(.file(path, root: bundle.assetsURL)))
                } else {
                    picture(.asset(bundle.assetsURL.appending(path: path)))
                }
            }
        case .dataFile(let path):
            if let bundle { picture(.media(.file(path, root: bundle.dataFolder))) }
        case .deferred(let key):
            if let bundle { picture(.deferred(key, root: bundle.dataFolder)) }
        case .remote(let url):
            if let bundle {
                picture(
                    .media(.remote(url, extensionID: bundle.id, permissions: bundle.manifest.permissions)))
            }
        case .fileIcon(let path):
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .aspectRatio(contentMode: contentMode)
                .accessibilityLabel(Text(verbatim: image.altText ?? ""))
                .accessibilityHidden(image.altText == nil)
        }
    }

    @ViewBuilder
    private func symbol(_ name: String) -> some View {
        switch symbolStyle {
        case .tile:
            IconTile(
                symbol: name, tint: tileTint ?? SettingsTab.extensions.tint, extent: IconCache.appIconBody)
        case .result where tint == nil:
            ResultRowSymbol(name: name)
        case .glyph, .result:
            SymbolImage(name: name, size: side, fitsBounds: true)
                .foregroundStyle(tint ?? Theme.Colors.textPrimary)
        case .control:
            SymbolImage(name: name, size: side, monochrome: true, fitsBounds: true)
                .foregroundStyle(tint ?? Theme.Colors.textSecondary)
        }
    }

    private func picture(_ source: ExtensionPicture.Source) -> some View {
        let color: Color? = if case .svg = source { tint ?? .primary } else { tint }
        return ExtensionPicture(
            source: source, revision: image.revision, size: size, contentMode: contentMode, tint: color,
            altText: image.altText, showsPlaceholder: showsPlaceholder,
            animated: image.animated == true && Motion.isEnabled && !reduceMotion,
            loadImage: loadImage, tracksScrollVisibility: tracksScrollVisibility)
    }

    private var tint: Color? {
        image.tint.flatMap(\.nsColor).map(Color.init(nsColor:))
    }

    private var clip: AnyShape {
        switch image.mask {
        case .circle: AnyShape(Circle())
        case .roundedRectangle: AnyShape(RoundedRectangle(cornerRadius: side / 5, style: .continuous))
        case nil: AnyShape(Rectangle())
        }
    }
}

extension ExtensionImageView {
    init(
        image: ExtensionUI.Image, bundle: ExtensionBundle?, side: CGFloat, symbolStyle: SymbolStyle,
        loadImage: ((String) async -> String?)? = nil, tracksScrollVisibility: Bool = true
    ) {
        self.init(
            image: image, bundle: bundle, size: CGSize(width: side, height: side), symbolStyle: symbolStyle,
            loadImage: loadImage, tracksScrollVisibility: tracksScrollVisibility)
    }

    static func menuIcon(
        _ image: ExtensionUI.Image, bundle: ExtensionBundle, session: ExtensionScreenSession?,
        remoteImages: ExtensionDataImage.RemoteCache,
        style: SymbolStyle, maximumSide: CGFloat?, tracksScrollVisibility: Bool, surfaceVisible: Bool
    ) -> PopoverMenuIcon {
        if image.tint == nil, image.mask == nil, image.darkSource == nil, image.animated != true {
            switch image.source {
            case .symbol(let name) where NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil:
                return .symbol(name)
            case .asset(let path) where style == .glyph && !path.hasSuffix(".svg"):
                return .image(path: bundle.assetsURL.appending(path: path).path, stamp: bundle.iconStamp)
            case .dataFile(let path) where style == .glyph:
                let url = bundle.dataFolder.appending(path: path)
                let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate
                return .image(
                    path: url.path,
                    stamp: image.revision ?? modified.map { Int($0.timeIntervalSince1970 * 1000) } ?? 0)
            case .fileIcon(let path) where style == .glyph:
                return .file(path: path)
            default:
                break
            }
        }
        let run = session?.run
        let token = run?.screen?.token
        return .custom { [weak run] side in
            AnyView(
                ExtensionImageView(
                    image: image, bundle: bundle, side: min(side, maximumSide ?? side), symbolStyle: style,
                    loadImage: { [weak run] key in await run?.loadImage(key, on: token) },
                    tracksScrollVisibility: tracksScrollVisibility
                )
                .frame(width: side, height: side)
                .accessibilityHidden(style == .control)
                .environment(\.extensionRemoteImages, remoteImages)
                .environment(\.extensionMediaVisible, surfaceVisible))
        }
    }
}

extension ExtensionUI.Image {
    func source(for scheme: ColorScheme) -> Source {
        scheme == .dark ? darkSource ?? source : source
    }
}

struct ExtensionMarkdownImage: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: MarkdownImage
    let bundle: ExtensionBundle?

    var body: some View {
        if let source = image.source(in: bundle) {
            let side = (image.height ?? image.width).map { CGFloat($0) }
            let height = metrics.scaled(side ?? Theme.Size.extensionMarkdownImageHeight)
            GeometryReader { geometry in
                let width = min(
                    geometry.size.width,
                    image.width.map { metrics.scaled(CGFloat($0)) } ?? geometry.size.width)
                ExtensionPicture(
                    source: .media(source), revision: nil, size: CGSize(width: width, height: height),
                    contentMode: .fit, tint: image.color, altText: image.altText, showsPlaceholder: true,
                    animated: Motion.isEnabled && !reduceMotion, loadImage: nil, tracksScrollVisibility: true
                )
                .frame(maxWidth: .infinity)
            }
            .frame(height: height)
        } else if let altText = image.altText {
            Text(verbatim: altText)
        }
    }
}

private struct ExtensionPicture: View {
    enum Source: Equatable {
        case asset(URL)
        case svg(String, root: URL)
        case media(ExtensionDataImage.Source)
        case deferred(String, root: URL)
    }

    private struct Request: Equatable {
        let source: Source
        let revision: Int?
        let maxPixel: Int
        let animated: Bool
    }

    @Environment(\.displayScale) private var displayScale
    @Environment(\.extensionMediaVisible) private var surfaceVisible
    @Environment(\.extensionRemoteImages) private var remoteImages
    let source: Source
    let revision: Int?
    let size: CGSize
    let contentMode: ContentMode
    let tint: Color?
    let altText: String?
    let showsPlaceholder: Bool
    let animated: Bool
    let loadImage: ((String) async -> String?)?
    let tracksScrollVisibility: Bool
    @State private var isVisible = false
    @State private var result: (request: Request, image: Image?)?

    var body: some View {
        let request = Request(
            source: source, revision: revision,
            maxPixel: Int((max(size.width, size.height) * displayScale).rounded(.up)), animated: animated)
        let visibleRequest = surfaceVisible && (isVisible || !tracksScrollVisibility) ? request : nil
        Group {
            if let visibleRequest, let result, result.request == visibleRequest {
                if let image = result.image {
                    image
                        .renderingMode(tint == nil ? .original : .template)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .foregroundStyle(tint ?? .primary)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: altText ?? ""))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityHidden(altText == nil)
                } else if showsPlaceholder {
                    placeholder
                }
            } else {
                Color.clear.accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .onScrollVisibilityChange(threshold: 0.1) { visible in isVisible = visible }
        .onDisappear {
            isVisible = false
            result = nil
        }
        .task(id: visibleRequest) {
            guard !Task.isCancelled else { return }
            result = nil
            if let visibleRequest { await show(visibleRequest) }
        }
    }

    private var placeholder: some View {
        SymbolImage(name: "photo", size: min(size.width, size.height) * 0.36)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Image unavailable")
            .accessibilityValue(Text(verbatim: altText ?? ""))
            .accessibilityAddTraits(.isImage)
    }

    private func show(_ request: Request) async {
        let frames: [ExtensionDataImage.Frame]?
        switch request.source {
        case .svg(let path, let root):
            let mask = await ExtensionBundle.loadSVGMask(path, in: root)
            guard !Task.isCancelled else { return }
            result = (request, mask.map { Image(decorative: $0, scale: displayScale) })
            return
        case .asset(let url):
            let picture = await ImageThumbnail.loadAsync(url, maxPixel: CGFloat(request.maxPixel))
            guard !Task.isCancelled else { return }
            result = (request, picture.map(Image.init(nsImage:)))
            return
        case .media(let source):
            frames = await source.load(
                remoteImages: remoteImages, maxPixel: request.maxPixel, revision: request.revision,
                animated: request.animated)
        case .deferred(let key, let root):
            if let path = await loadImage?(key), !Task.isCancelled {
                frames = await ExtensionDataImage.load(
                    path, in: root, maxPixel: request.maxPixel, animated: request.animated)
            } else {
                frames = nil
            }
        }
        guard !Task.isCancelled else { return }
        guard let frames else {
            result = (request, nil)
            return
        }
        repeat {
            for frame in frames {
                guard !Task.isCancelled else { return }
                result = (request, Image(decorative: frame.image, scale: displayScale))
                guard frames.count > 1 else { return }
                do { try await Task.sleep(for: frame.duration) } catch { return }
            }
        } while !Task.isCancelled
    }
}
