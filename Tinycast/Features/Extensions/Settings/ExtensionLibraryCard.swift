import SwiftUI

extension View {
    func extensionStoreCard(hovered: Bool = false) -> some View {
        padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.lg)
            .background(
                hovered ? Theme.Colors.controlSurface : Theme.Colors.cardFill,
                in: .rect(cornerRadius: Theme.Radius.card))
    }
}

struct ExtensionLibraryCard<Icon: View, Actions: View>: View {
    let name: String
    let version: String
    let author: ExtensionManifest.Author
    let commands: [ExtensionManifest.Command]
    var isEnabled = true
    var isPinned = false
    var message: String?
    var release: ExtensionIndexFile.Entry?
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xl) {
                icon()
                    .frame(width: Theme.Size.storeGridIcon, height: Theme.Size.storeGridIcon)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.sm) {
                        let title = Text(verbatim: name).font(.title3.bold()).lineLimit(1)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Theme.Spacing.sm) {
                                title
                                Text(verbatim: version).font(.callout).foregroundStyle(.secondary)
                            }
                            title
                        }
                        .help(Text(verbatim: name + " " + version))
                        if !isEnabled { Text("Off").foregroundStyle(.secondary) }
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Pinned")
                                .help("Pinned")
                        }
                    }
                    StoreByline(author: author).font(.callout).foregroundStyle(.secondary)
                    if let message {
                        Text(verbatim: message).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ViewThatFits(in: .horizontal) {
                    capabilities(compact: false)
                    capabilities(compact: true)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.trailing, Theme.Spacing.md)
                actions().buttonBorderShape(.capsule)
            }
            if let release {
                ExtensionReleaseNotes(entry: release)
                    .padding(.leading, Theme.Size.storeGridIcon + Theme.Spacing.xl)
            }
        }
        .extensionStoreCard()
    }

    private func capabilities(compact: Bool) -> some View {
        let commandCount = commands.count
        let widgets = commands.count { $0.widget != nil }
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if commandCount > 0 {
                capability(
                    "cpu", count: commandCount, title: commandCount == 1 ? "Command" : "Commands",
                    compact: compact)
            }
            if widgets > 0 {
                capability(
                    "rectangle.3.group", count: widgets, title: widgets == 1 ? "Widget" : "Widgets",
                    compact: compact)
            }
        }
    }

    private func capability(
        _ icon: String, count: Int, title: LocalizedStringResource, compact: Bool
    ) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: icon).frame(width: Theme.Size.storeAccessory)
            Text(count, format: .number).monospacedDigit()
                .frame(minWidth: Theme.Size.storeAccessory, alignment: .trailing)
            if !compact { Text(title) }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(count.formatted())
        .help(Text(title))
    }
}

private struct ExtensionReleaseNotes: View {
    let entry: ExtensionIndexFile.Entry
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("What’s New", isExpanded: $expanded) {
            if expanded {
                StoreDocument(
                    media: .init(id: entry.id, path: entry.changelog, kind: .changelog),
                    entry: entry, latestOnly: true
                )
                .padding(.vertical, Theme.Spacing.sm)
            }
        }
    }
}
