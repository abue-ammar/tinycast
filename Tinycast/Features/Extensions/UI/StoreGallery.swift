import SwiftUI

struct StoreCarousel: View {
    let entry: ExtensionIndexFile.Entry
    let open: (Int) -> Void
    @State private var hovered = false
    @State private var current: Int? = 0
    @State private var scrollable = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Theme.Spacing.xl) {
                ForEach(entry.screenshots.indices, id: \.self) { index in
                    Button {
                        open(index)
                    } label: {
                        StoreScreenshot(entry: entry, index: index, fullSize: false)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                min(
                                    Theme.Size.storeScreenshotWidth,
                                    width * (entry.screenshots.count > 1 ? 0.8 : 1))
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Preview \(index + 1)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollPosition(id: $current, anchor: .center)
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentSize.width > $0.containerSize.width
        } action: { _, value in
            scrollable = value
        }
        .overlay {
            if scrollable {
                GalleryArrows(index: $current, count: entry.screenshots.count)
                    .opacity(hovered ? 1 : 0)
                    .allowsHitTesting(hovered)
            }
        }
        .onHover { hovered = $0 }
    }
}

struct StoreLightbox: View {
    let entry: ExtensionIndexFile.Entry
    @Binding var preview: Int?
    @FocusState private var focused: Bool

    var body: some View {
        let page = Binding<Int?>(
            get: { preview },
            set: { if let id = $0, preview != nil { preview = id } }
        )
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(entry.screenshots.indices, id: \.self) { index in
                    StoreScreenshot(entry: entry, index: index, fullSize: true)
                        .accessibilityLabel("Preview \(index + 1)")
                        .containerRelativeFrame([.horizontal, .vertical])
                        .background { Color.clear.contentShape(.rect).onTapGesture { preview = nil } }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: page, anchor: .leading)
        .clipped()
        .padding(.horizontal, Theme.Spacing.xxxl + Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.xxxl)
        .background { Color.black.opacity(0.56).onTapGesture { preview = nil } }
        .overlay { GalleryArrows(index: page, count: entry.screenshots.count) }
        .overlay(alignment: .topLeading) {
            GalleryButton(title: "Close", symbol: "xmark") { preview = nil }
                .padding(Theme.Spacing.md)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .task {
            await Task.yield()
            if !Task.isCancelled { focused = true }
        }
        .onKeyPress(.escape) {
            preview = nil
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { event in
            guard let preview, event.modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else {
                return .ignored
            }
            let next = preview + (event.key == .leftArrow ? -1 : 1)
            if entry.screenshots.indices.contains(next) { self.preview = next }
            return .handled
        }
    }
}

private struct GalleryArrows: View {
    @Binding var index: Int?
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = index ?? 0
        HStack {
            if current > 0 {
                GalleryButton(title: "Previous", symbol: "chevron.left") { move(to: current - 1) }
            }
            Spacer(minLength: 0)
            if current + 1 < count {
                GalleryButton(title: "Next", symbol: "chevron.right") { move(to: current + 1) }
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
    }

    private func move(to next: Int) {
        withAnimation(reduceMotion ? nil : .snappy) { index = next }
    }
}

struct GalleryButton: View {
    let title: LocalizedStringResource
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(width: Theme.Size.storeGalleryButton, height: Theme.Size.storeGalleryButton)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .frosted(in: Circle())
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }
}

private struct StoreScreenshot: View {
    let entry: ExtensionIndexFile.Entry
    let index: Int
    let fullSize: Bool
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        let path = entry.screenshots[index]
        Color.clear.aspectRatio(1.6, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else if failed {
                    Label("Unavailable", systemImage: "photo")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row))
            .task(id: path) {
                let media = ExtensionStoreMedia(id: entry.id, path: path, kind: .screenshot(index))
                image = nil
                failed = false
                let loaded = try? await media.screenshot(fullSize: fullSize)
                guard !Task.isCancelled else { return }
                image = loaded
                failed = loaded == nil
            }
    }
}
