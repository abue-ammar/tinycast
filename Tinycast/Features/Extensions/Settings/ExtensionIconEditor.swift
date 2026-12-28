import SwiftUI
import UniformTypeIdentifiers

struct ExtensionIconEditor: View {
    let bundle: ExtensionBundle
    @Binding var record: ExtensionRecord
    @Binding var importURL: URL?

    @State private var search = ""
    @State private var choosingFile = false
    @State private var failedImport = false

    var body: some View {
        Section {
            DisclosureGroup("Launcher icon") {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    let icon = bundle.icon(record: record)
                    HStack(spacing: Theme.Spacing.md) {
                        IconTile(icon, extent: IconCache.appIconBody)
                            .frame(width: Theme.Size.resultRowIcon, height: Theme.Size.resultRowIcon)
                            .accessibilityHidden(true)
                        Text(verbatim: bundle.manifest.name)
                        Spacer()
                    }
                    previews(icon)
                    colors(icon.tint)
                    symbols(icon.glyph)
                    HStack {
                        Button("Import SVG…") { choosingFile = true }
                        if importURL != nil { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Restore Defaults") {
                            record.iconGlyph = nil
                            record.iconTint = nil
                            failedImport = false
                            search = ""
                        }
                        .disabled(record.iconGlyph == nil && record.iconTint == nil)
                    }
                    if failedImport {
                        Label(
                            "Choose a single-color SVG up to 64 KiB with a transparent background.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    #if DEBUG
                        if bundle.origin == .developer {
                            Text(verbatim: manifestField(for: icon))
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    #endif
                }
                .disabled(importURL != nil)
                .dropDestination(for: URL.self, isEnabled: importURL == nil) { urls, _ in
                    guard urls.count == 1 else {
                        failedImport = true
                        return
                    }
                    importURL = urls.first
                }
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.svg]) { result in
            switch result {
            case .success(let url): importURL = url
            case .failure: failedImport = true
            }
        }
        .task(id: importURL) {
            guard let url = importURL else { return }
            let data = await Self.importSVG(url)
            guard !Task.isCancelled, importURL == url else { return }
            if let data { record.iconGlyph = .svg(data) }
            failedImport = data == nil
            importURL = nil
        }
    }

    @concurrent static func importSVG(_ url: URL) async -> Data? {
        guard url.isFileURL, url.pathExtension.lowercased() == "svg" else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return ExtensionBundle.readSVG(url.lastPathComponent, in: url.deletingLastPathComponent())?.data
    }

    private func previews(_ icon: TileArtwork) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            preview(icon, "Default", .standard)
            preview(icon, "Dark", .init(material: .regular, shade: .dark, tint: .accent))
            preview(
                icon, LocalizedStringResource("icon-style-clear", defaultValue: "Clear"),
                .init(material: .clear, shade: .automatic, tint: .accent))
            preview(
                icon, "Tinted",
                .init(material: .tinted, shade: .automatic, tint: IconCache.style.tileTheme.tint))
        }
    }

    private func preview(
        _ icon: TileArtwork, _ title: LocalizedStringResource, _ theme: SystemIconTheme
    ) -> some View {
        VStack {
            IconTile(icon, preview: theme)
                .frame(width: Theme.Size.dialogIcon, height: Theme.Size.dialogIcon)
                .accessibilityHidden(true)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func colors(_ tint: IconTint) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(IconTint.allCases, id: \.self) { color in
                Button {
                    record.iconTint = color
                } label: {
                    Circle().fill(Theme.IconTile.fill(color))
                        .frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                        .overlay {
                            if color == tint {
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(color.title))
                .accessibilityAddTraits(color == tint ? .isSelected : [])
                .help(Text(color.title))
            }
        }
    }

    private func symbols(_ glyph: TileArtwork.Glyph) -> some View {
        let matches = Self.symbols(matching: search)
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            TextField("Search or enter an SF Symbol name", text: $search)
                .onSubmit {
                    if let name = matches.first { select(name) }
                }
                .submitScope()
            if matches.isEmpty {
                Text("No matching symbols").foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.resultRowIcon))]) {
                    ForEach(matches, id: \.self) { name in
                        let selected = glyph == .symbol(name)
                        Button {
                            select(name)
                        } label: {
                            Image(systemName: name)
                                .frame(width: Theme.Size.resultRowIcon, height: Theme.Size.resultRowIcon)
                                .background(
                                    selected ? Theme.Colors.selection : .clear,
                                    in: RoundedRectangle(cornerRadius: Theme.Radius.menu))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: name))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(name)
                    }
                }
            }
        }
    }

    private func select(_ name: String) {
        failedImport = false
        record.iconGlyph = .symbol(name)
    }

    static func symbols(matching search: String) -> [String] {
        let name = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var matches = suggestions.filter {
            name.isEmpty || $0.contains(name) || keywords[$0]?.contains(name) == true
        }
        if !matches.contains(name), ExtensionManifest.Icon(symbol: name).isValid,
            NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        {
            matches.insert(name, at: 0)
        }
        return matches
    }

    private static let keywords = [
        "mug.fill": "coffee tea", "cup.and.saucer.fill": "coffee tea", "clock.fill": "time alarm",
        "moon.fill": "sleep night", "timer": "time countdown", "terminal.fill": "code shell",
        "paintbrush.fill": "design color", "globe": "web browser", "envelope.fill": "mail email"
    ]

    private static let suggestions = [
        "puzzlepiece.extension.fill", "star.fill", "heart.fill", "bolt.fill", "mug.fill",
        "cup.and.saucer.fill", "moon.fill",
        "sun.max.fill", "flame.fill", "leaf.fill", "clock.fill", "timer", "calendar", "bell.fill",
        "checklist", "doc.fill", "folder.fill", "tray.fill", "envelope.fill", "paperplane.fill",
        "message.fill", "bubble.left.fill", "person.fill", "globe", "link", "network", "cloud.fill",
        "terminal.fill", "hammer.fill", "gearshape.fill", "cpu", "square.grid.2x2.fill", "display",
        "book.fill", "bookmark.fill", "photo.fill", "music.note", "play.fill", "camera.fill", "video.fill",
        "map.fill", "chart.bar.fill", "paintbrush.fill", "lock.fill", "key.fill", "tag.fill", "gift.fill"
    ]

    #if DEBUG
        private func manifestField(for icon: TileArtwork) -> String {
            let key: String
            let value: String
            switch icon.glyph {
            case .symbol(let name): (key, value) = ("symbol", name)
            case .svg:
                (key, value) = (
                    "svg",
                    record.iconGlyph == nil
                        ? bundle.manifest.icon.svg ?? "assets/icon.svg" : "assets/icon.svg"
                )
            }
            return #""icon": { "\#(key)": "\#(value)", "tint": "\#(icon.tint.rawValue)" }"#
        }
    #endif
}

private extension IconTint {
    var title: LocalizedStringResource {
        switch self {
        case .gray: "Gray"
        case .graphite: "Graphite"
        case .blue: "Blue"
        case .cyan: "Cyan"
        case .mint: "Mint"
        case .green: "Green"
        case .yellow: "Yellow"
        case .orange: "Orange"
        case .red: "Red"
        case .pink: "Pink"
        case .purple: "Purple"
        case .indigo: "Indigo"
        case .brown: "Brown"
        }
    }
}
