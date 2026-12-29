import SwiftUI

struct ExtensionListView: View {
    @Environment(\.metrics) private var metrics
    let list: ExtensionUI.List
    let bundle: ExtensionBundle?
    let selection: Int
    let scroll: ScrollIntent
    let onSelect: (Int) -> Void
    let onActivate: (Int) -> Void
    let onActions: (Int) -> Void
    let noteScroll: (String?) -> Void
    let pageEnd: ExtensionPageFooter?
    let loadImage: (String) async -> String?

    private enum Row: Identifiable {
        case header(section: Int, title: String?, subtitle: String?)
        case item(ExtensionUI.List.Item, index: Int)

        var id: String {
            switch self {
            case .header(let section, _, _): "header-\(section)"
            case .item(let item, _): "item-" + item.id
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        var index = 0
        for (section, content) in list.sections.enumerated() {
            if content.title != nil || content.subtitle != nil {
                rows.append(.header(section: section, title: content.title, subtitle: content.subtitle))
            }
            for item in content.items {
                rows.append(.item(item, index: index))
                index += 1
            }
        }
        return rows
    }

    /// One icon keeps the slot on every row, so the titles start at the same place.
    private var showsImages: Bool {
        list.sections.contains { $0.items.contains { $0.image != nil } }
    }

    var body: some View {
        let rows = rows
        let firstIsSection = if case .header = rows.first { true } else { false }
        let showsImages = showsImages
        let selectedID = rows.first {
            if case .item(_, selection) = $0 { true } else { false }
        }?.id
        let restoredRow: String? = if case .restoreRow(let id) = scroll.kind { "item-" + id } else { nil }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // The first heading mounts with the stack, as in UninstallList.
                    if case .header(_, let title, let subtitle) = rows.first {
                        SectionHeader(title: title, subtitle: subtitle, isFirst: true)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(rows.dropFirst(firstIsSection ? 1 : 0)) { row in
                        switch row {
                        case .header(_, let title, let subtitle):
                            SectionHeader(title: title, subtitle: subtitle)
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                        case .item(let item, let index):
                            ExtensionListRow(
                                item: item, bundle: bundle, showsImage: showsImages,
                                showsPreview: list.showsPreview == true,
                                selected: index == selection, loadImage: loadImage
                            )
                            .selectionFrame(index == selection)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect(index) }
                            .simultaneousGesture(
                                TapGesture(count: 2).onEnded {
                                    onSelect(index)
                                    onActivate(index)
                                }
                            )
                            .onRightClick { onActions(index) }
                        }
                    }
                    pageEnd
                }
                .scrollTargetLayout()
                .padding(.horizontal, metrics.spacing.md)
                .padding(
                    .top, metrics.collectionTopInset(includesHeader: false, firstIsSection: firstIsSection)
                )
                .padding(.bottom, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .modifier(
                ExtensionScroll { anchor in
                    guard let anchor, anchor.hasPrefix("item-") else { return }
                    noteScroll(String(anchor.dropFirst("item-".count)))
                }
            )
            .scrollFollowsSelection(
                scroll, row: selectedID, atOrigin: selection == 0, proxy: proxy, restoredRow: restoredRow)
        }
    }
}

private struct ExtensionListRow: View {
    @Environment(\.metrics) private var metrics
    let item: ExtensionUI.List.Item
    let bundle: ExtensionBundle?
    let showsImage: Bool
    let showsPreview: Bool
    let selected: Bool
    let loadImage: (String) async -> String?
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            if showsImage { icon }
            if showsPreview {
                VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                    title
                    if let subtitle = item.subtitle {
                        Text(subtitle)
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .layoutPriority(1)
            } else {
                title.layoutPriority(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: metrics.spacing.lg)
            if let accessories = item.accessories, !accessories.isEmpty {
                HStack(spacing: metrics.spacing.sm) {
                    ForEach(accessories.indices, id: \.self) { index in
                        ExtensionListAccessory(
                            accessory: accessories[index], bundle: bundle, loadImage: loadImage)
                    }
                }
                .font(metrics.typography.rowTrailing)
                .lineLimit(1)
                .layoutPriority(1)
            }
        }
        .frame(minHeight: metrics.size.resultRowIcon)
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill)
        )
        .accessibilityElement(children: .combine)
        .armedHover($hovered)
    }

    private var title: some View {
        Text(item.title).font(metrics.typography.rowTitle).lineLimit(1)
    }

    @ViewBuilder
    private var icon: some View {
        let side = metrics.size.resultRowIcon
        if let image = item.image {
            ExtensionImageView(
                image: image, bundle: bundle, side: side, symbolStyle: showsPreview ? .result : .tile,
                loadImage: loadImage)
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }
}

private struct ExtensionListAccessory: View {
    @Environment(\.metrics) private var metrics
    let accessory: ExtensionUI.List.Accessory
    let bundle: ExtensionBundle?
    let loadImage: (String) async -> String?

    var body: some View {
        switch accessory {
        case .text(let text):
            Text(text).foregroundStyle(.secondary)
        case .tag(let text, let color):
            ExtensionTag(title: text, color: color)
        case .date(let date):
            Text(date, format: .dateTime.year().month().day())
                .foregroundStyle(.secondary)
        case .icon(let image, let tooltip):
            ExtensionImageView(
                image: image, bundle: bundle, side: metrics.scaled(Theme.Typography.menuSymbolSize),
                symbolStyle: .glyph, loadImage: loadImage
            )
            .help(tooltip)
            .accessibilityRepresentation { Text(tooltip) }
        }
    }
}

struct ExtensionTag: View {
    @Environment(\.metrics) private var metrics
    let title: String
    let color: ExtensionUI.Color

    var body: some View {
        let fill = color.nsColor.map(Color.init(nsColor:))
        Text(verbatim: title)
            .padding(.horizontal, metrics.spacing.sm)
            .padding(.vertical, metrics.spacing.xxs)
            .background(fill?.opacity(0.2) ?? Theme.Colors.controlSurface, in: Capsule())
    }
}
