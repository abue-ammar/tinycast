import SwiftUI

enum StoreDetailTab: CaseIterable {
    case overview, commands, history

    func next(backwards: Bool, hasCommands: Bool) -> Self {
        let tabs = Self.allCases.filter { hasCommands || $0 != .commands }
        guard let index = tabs.firstIndex(of: self) else { return .overview }
        return tabs[(index + (backwards ? -1 : 1) + tabs.count) % tabs.count]
    }
}

struct ExtensionStoreDetail<Actions: View>: View {
    let entry: ExtensionIndexFile.Entry
    let listing: ExtensionStoreListing
    let count: Int?
    let matchedCommand: String?
    @Binding var preview: Int?
    @Binding var page: StoreDetailTab
    var overlaysPaletteBars = false
    @ViewBuilder let actions: Actions

    var body: some View {
        let showingPreview = preview != nil
        VStack(alignment: .leading, spacing: 0) {
            header
            tabs
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                    content
                    if page != .history { permissions }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.xxl)
                .hideNativeScrollers()
            }
            .thinScrollbar()
            .id(page)
            .clipped()
        }
        .allowsHitTesting(!showingPreview)
        .accessibilityHidden(showingPreview)
        .blur(radius: showingPreview ? Theme.Spacing.sm : 0)
        .overlay {
            if let preview, entry.screenshots.indices.contains(preview) {
                StoreLightbox(entry: entry, preview: $preview)
                    .ignoresSafeArea(.container, edges: overlaysPaletteBars ? .vertical : [])
                    .transition(.opacity)
            }
        }
        .onChange(of: entry.screenshots) { _, _ in preview = nil }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.xl) {
                    identity
                    Spacer(minLength: 0)
                    controls
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    identity
                    controls
                }
            }
            if !listing.canCancel, let message = listing.message {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.top, Theme.Spacing.xl)
    }

    private var identity: some View {
        HStack(spacing: Theme.Spacing.xl) {
            ExtensionStoreIcon(entry: entry)
                .frame(width: Theme.Size.storeListingIcon, height: Theme.Size.storeListingIcon)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: entry.name)
                    .font(.title.bold())
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Theme.Spacing.sm) {
                    StoreByline(author: entry.author)
                    if listing.isPinned {
                        Label("Pinned", systemImage: "pin.fill")
                    } else if listing.isInstalled {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.Colors.success)
                    }
                }
                .lineLimit(1)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Theme.Spacing.xl) {
            if listing.canCancel, let message = listing.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(-1)
            }
            actions
        }
    }

    private var tabs: some View {
        HStack(spacing: Theme.Spacing.xxl) {
            tab(.overview, title: "Overview")
            if !entry.commands.isEmpty {
                tab(.commands, title: "Commands", count: entry.commands.count)
            }
            tab(.history, title: "What’s New")
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.top, Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) { Divider() }
    }

    private func tab(_ target: StoreDetailTab, title: LocalizedStringResource, count: Int? = nil) -> some View
    {
        Button {
            page = target
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(title).fontWeight(.medium)
                if let count {
                    Text(count, format: .number).font(.caption).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(page == target ? .primary : .secondary)
            .padding(.vertical, Theme.Spacing.lg)
            .overlay(alignment: .bottom) {
                if page == target {
                    Capsule().fill(.tint).frame(height: Theme.Spacing.xxs)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(page == target ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .overview:
            facts
            if !entry.screenshots.isEmpty {
                StoreCarousel(entry: entry) { preview = $0 }
            }
            StoreDocument(media: .init(id: entry.id, path: entry.readme, kind: .readme), entry: entry)
        case .commands:
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach(
                    ExtensionStoreSearch.orderedCommands(entry.commands, matching: matchedCommand), id: \.name
                ) { command in
                    commandRow(command)
                }
            }
        case .history:
            StoreDocument(media: .init(id: entry.id, path: entry.changelog, kind: .changelog), entry: entry)
        }
    }

    private func commandRow(_ command: ExtensionManifest.Command) -> some View {
        HStack(spacing: Theme.Spacing.lg) {
            Group {
                if let symbol = command.icon?.symbol,
                    NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil
                {
                    IconTile(
                        symbol: symbol,
                        tint: command.icon?.tint.flatMap { IconTint(rawValue: $0.rawValue) }
                            ?? entry.storeTint)
                } else {
                    ExtensionStoreIcon(entry: entry)
                }
            }
            .frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: command.title).fontWeight(.medium)
                    .foregroundStyle(command.name == matchedCommand ? Color.accentColor : .primary)
                if let subtitle = command.subtitle, subtitle != entry.name {
                    Text(verbatim: subtitle).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var facts: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Theme.Size.storeFactWidth), spacing: Theme.Spacing.md)],
            alignment: .leading, spacing: Theme.Spacing.xl
        ) {
            fact("Version", entry.version)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(
                entry.versionPublishedAt)
            {
                fact("Updated", date.formatted(date: .abbreviated, time: .omitted))
            }
            if let count { fact("Installs", count.formatted()) }
            if !entry.categories.isEmpty {
                fact(
                    "Categories",
                    entry.categories.map(ExtensionStoreSearch.categoryTitle).joined(separator: " · "))
            }
        }
    }

    private func fact(_ title: LocalizedStringResource, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).fontWeight(.medium)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Divider().padding(.bottom, Theme.Spacing.md)
            Label("Permissions", systemImage: "lock.shield")
                .font(.headline).accessibilityAddTraits(.isHeader)
            let targets = entry.automationTargets ?? []
            if entry.permissions.isEmpty && targets.isEmpty {
                Text("None").foregroundStyle(.secondary)
            }
            ForEach(entry.permissions, id: \.self) { permission in
                Text(permission.title)
            }
            ForEach(targets, id: \.self) { target in Text("Automation for \(target)") }
        }
    }
}

struct StoreDocument: View {
    @Environment(\.metrics) private var metrics
    let media: ExtensionStoreMedia
    let entry: ExtensionIndexFile.Entry
    var latestOnly = false
    @State private var document: MarkdownBlock.Document?
    @State private var retry = 0
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.storeParagraph) {
            if case .readme = media.kind {
                Text(verbatim: entry.description)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if failed {
                Button("Retry") { retry += 1 }
            } else if let document {
                let blocks = ExtensionStoreMedia.document(document.blocks, for: entry, latestOnly: latestOnly)
                ForEach(blocks.enumerated(), id: \.offset) { index, block in
                    if case .heading(let level, let title) = block {
                        MarkdownText(source: title, bundle: nil)
                            .font(heading(level))
                            .padding(.top, index == 0 ? 0 : Theme.Spacing.md)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        MarkdownView(blocks: [block], bundle: nil)
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .font(.system(size: metrics.scaled(Theme.Typography.storeBodySize)))
        .foregroundStyle(.primary)
        .lineSpacing(metrics.spacing.xs)
        .frame(maxWidth: Theme.Size.storeReadingWidth, alignment: .leading)
        .environment(\.markdownReferences, document?.references ?? [:])
        .task(id: "\(media.path)-\(retry)") {
            failed = false
            document = nil
            let loaded = try? await media.markdown()
            guard !Task.isCancelled else { return }
            failed = loaded == nil
            document = loaded
        }
    }

    private func heading(_ level: Int) -> Font {
        switch level {
        case 1: .title.bold()
        case 2: .title2.bold()
        default: .title3.weight(.semibold)
        }
    }
}
