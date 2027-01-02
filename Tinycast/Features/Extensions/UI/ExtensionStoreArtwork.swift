import SwiftUI

struct ExtensionStoreIcon: View {
    let entry: ExtensionIndexFile.Entry
    var extent: CGFloat = 1
    @State private var loaded: (path: String, bytes: Data)?

    var body: some View {
        let symbol = entry.icon.symbol.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil ? nil : $0
        }
        let path = entry.iconMedia.glyph
        let mask = loaded.flatMap { $0.path == path ? $0.bytes : nil }
        let glyph =
            symbol.map(TileArtwork.Glyph.symbol) ?? mask.map(TileArtwork.Glyph.mask)
            ?? .symbol(SettingsTab.extensions.systemImage)
        let tint = entry.storeTint
        IconTile(TileArtwork(glyph: glyph, tint: tint), extent: extent)
            .accessibilityHidden(true)
            .task(id: symbol == nil ? path : nil) {
                guard symbol == nil, mask == nil else { return }
                let media = ExtensionStoreMedia(id: entry.id, path: path, kind: .glyph)
                guard let data = try? await media.load(), !Task.isCancelled else { return }
                loaded = (path, data)
            }
    }
}

extension ExtensionIndexFile.Entry {
    var storeTint: IconTint {
        icon.tint.flatMap { IconTint(rawValue: $0.rawValue) } ?? SettingsTab.extensions.tint
    }
}

/// The catalog includes an author name and handle, but no verified avatar.
struct StoreAuthorMark: View {
    @Environment(\.metrics) private var metrics
    let author: ExtensionManifest.Author
    var size = Theme.Size.storeAvatar

    var body: some View {
        let colors: [IconTint] = [.indigo, .pink, .blue, .purple, .brown, .graphite, .green, .orange]
        let index = author.github.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % colors.count }
        Text(verbatim: String(author.name.prefix(1)).uppercased())
            .font(metrics.typography.compactKeyCap.bold())
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(IconTilePaint.fill(colors[index], shaded: true)))
            .help(author.name)
            .accessibilityLabel(Text(verbatim: author.name))
    }
}

struct StoreByline: View {
    let author: ExtensionManifest.Author

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            StoreAuthorMark(author: author).accessibilityHidden(true)
            Text(verbatim: author.name).lineLimit(1)
        }
        .help(Text(verbatim: "@\(author.github)"))
    }
}

struct StoreIndicators: View {
    @Environment(\.metrics) private var metrics
    let entry: ExtensionIndexFile.Entry
    let count: Int?
    var inPalette = false

    private var iconWidth: CGFloat? { inPalette ? metrics.scaled(Theme.Typography.menuSymbolSize) : nil }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            let widgets = entry.commands.count { $0.widget != nil }
            if widgets > 0 {
                indicator("rectangle.3.group", count: widgets, title: widgets == 1 ? "Widget" : "Widgets")
            }
            if !entry.commands.isEmpty {
                indicator(
                    "cpu", count: entry.commands.count,
                    title: entry.commands.count == 1 ? "Command" : "Commands")
            }
            if let count {
                installCount(count)
            }
            if inPalette {
                StoreAuthorMark(author: entry.author, size: metrics.scaled(Theme.Size.storeAccessory))
            }
        }
        .fixedSize()
    }

    private func indicator(_ symbol: String, count: Int, title: LocalizedStringResource) -> some View {
        Image(systemName: symbol)
            .frame(width: iconWidth)
            .help(Text(verbatim: count.formatted() + " " + title.resolved()))
            .accessibilityLabel(Text(title))
            .accessibilityValue(count.formatted())
    }

    private func installCount(_ count: Int) -> some View {
        let format = IntegerFormatStyle<Int>.number.notation(.compactName).precision(.fractionLength(0...1))
        return HStack(spacing: metrics.spacing.sm) {
            Image(systemName: "arrow.down.circle").frame(width: iconWidth)
            ZStack(alignment: .leading) {
                // Reserve a full compact count in the current locale and palette font.
                if inPalette { Text(999_900, format: format).hidden() }
                Text(count, format: format)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .help(String(localized: "Installs") + "  " + count.formatted())
        .accessibilityLabel("Installs")
        .accessibilityValue(count.formatted())
    }
}

/// The installer reports bytes only during the download. Keep later stages indeterminate.
struct StoreTransferButton: View {
    let listing: ExtensionStoreListing
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            if let fraction = listing.downloadFraction {
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .fontWeight(.medium)
            } else if !listing.isQueued {
                ProgressView().controlSize(.small)
            }
            Button(action: cancel) {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.25), lineWidth: Theme.Size.contextRingStroke)
                    if let fraction = listing.downloadFraction {
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(
                                .tint,
                                style: StrokeStyle(lineWidth: Theme.Size.contextRingStroke, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "stop.fill").font(.caption2).foregroundStyle(.tint)
                    } else {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }
                .frame(width: Theme.Size.settingsRowButton, height: Theme.Size.settingsRowButton)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Cancel")
            .accessibilityLabel("Cancel")
        }
        .fixedSize()
    }
}
