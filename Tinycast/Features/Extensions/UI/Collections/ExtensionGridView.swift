import SwiftUI

struct ExtensionGridView: View {
    @Environment(\.metrics) private var metrics
    let grid: ExtensionUI.Grid
    let bundle: ExtensionBundle?
    let selection: Int
    let scroll: ScrollIntent
    let onSelect: (Int) -> Void
    let onActivate: (Int) -> Void
    let onActions: (Int) -> Void
    let noteScroll: (String?) -> Void
    let pageEnd: ExtensionPageFooter?
    let loadImage: (String) async -> String?

    private enum Element: Identifiable {
        case header(section: Int, title: String?, subtitle: String?)
        /// `start` is its first cell's flat selection index.
        case row(id: String, start: Int, items: [ExtensionUI.Grid.Item])

        var id: String {
            switch self {
            case .header(let section, _, _): "header-\(section)"
            case .row(let id, _, _): id
            }
        }
    }

    /// Rows, not cells, are the scroll targets. See docs/features/emoji.md#rendering.
    private var elements: [Element] {
        var elements: [Element] = []
        var start = 0
        for (section, content) in grid.sections.enumerated() {
            if content.title != nil || content.subtitle != nil {
                elements.append(.header(section: section, title: content.title, subtitle: content.subtitle))
            }
            for offset in stride(from: 0, to: content.items.count, by: grid.columnCount) {
                let items = Array(content.items[offset...].prefix(grid.columnCount))
                elements.append(.row(id: "row-" + content.items[offset].id, start: start, items: items))
                start += items.count
            }
        }
        return elements
    }

    private func holdsSelection(_ element: Element) -> Bool {
        guard case .row(_, let start, let items) = element else { return false }
        return (start..<start + items.count).contains(selection)
    }

    var body: some View {
        let elements = elements
        let firstIsSection = if case .header = elements.first { true } else { false }
        let restoredRow = restoredRow(in: elements)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // The first heading mounts with the stack, as in UninstallList.
                    if case .header(_, let title, let subtitle) = elements.first {
                        SectionHeader(title: title, subtitle: subtitle, isFirst: true)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, -metrics.spacing.md)
                    }
                    ForEach(elements.dropFirst(firstIsSection ? 1 : 0)) { element in
                        switch element {
                        case .header(_, let title, let subtitle):
                            SectionHeader(title: title, subtitle: subtitle)
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.horizontal, -metrics.spacing.md)
                        case .row(_, let start, let items):
                            ExtensionGridRow(
                                items: items, columns: grid.columnCount, layout: grid.layout, bundle: bundle,
                                selected: holdsSelection(element) ? selection - start : nil,
                                onSelect: { onSelect(start + $0) },
                                onActivate: { onActivate(start + $0) },
                                onActions: { onActions(start + $0) },
                                loadImage: loadImage
                            )
                            .padding(.bottom, metrics.spacing.md)
                            .selectionFrame(holdsSelection(element))
                        }
                    }
                    pageEnd
                }
                .scrollTargetLayout()
                .padding(.horizontal, metrics.size.emojiGridInset)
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
                    guard let anchor, anchor.hasPrefix("row-") else { return }
                    noteScroll(String(anchor.dropFirst("row-".count)))
                }
            )
            .scrollFollowsSelection(
                scroll, row: elements.first(where: holdsSelection)?.id,
                atOrigin: selection < grid.columnCount, proxy: proxy, restoredRow: restoredRow)
        }
    }

    private func restoredRow(in elements: [Element]) -> String? {
        guard case .restoreRow(let id) = scroll.kind else { return nil }
        return elements.first { element in
            guard case .row(_, _, let items) = element else { return false }
            return items.contains { $0.id == id }
        }?.id
    }
}

private struct ExtensionGridRow: View {
    @Environment(\.metrics) private var metrics
    let items: [ExtensionUI.Grid.Item]
    let columns: Int
    let layout: ExtensionUI.Grid.Layout?
    let bundle: ExtensionBundle?
    let selected: Int?
    let onSelect: (Int) -> Void
    let onActivate: (Int) -> Void
    let onActions: (Int) -> Void
    let loadImage: (String) async -> String?

    @State private var hovered: Int?

    private var spacing: CGFloat { metrics.spacing.md }

    /// The palette has a fixed metric width, so cells are sized without a measuring render pass.
    private var cellWidth: CGFloat {
        let contentWidth = metrics.size.panelWidth - metrics.size.emojiGridInset * 2
        return (contentWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns)
    }

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(Array(items.enumerated()), id: \.element.id) { column, item in
                ExtensionGridCell(
                    item: item, bundle: bundle, width: cellWidth, layout: layout,
                    selected: column == selected,
                    hovered: column == hovered, loadImage: loadImage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gridRowInteraction(
            cells: items.count, cellWidth: cellWidth, spacing: spacing, hovered: $hovered,
            onSelect: onSelect, onActivate: onActivate, onActions: onActions)
    }
}

/// Pure content: the row owns every gesture and the hover.
private struct ExtensionGridCell: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.colorScheme) private var colorScheme
    let item: ExtensionUI.Grid.Item
    let bundle: ExtensionBundle?
    let width: CGFloat
    let layout: ExtensionUI.Grid.Layout?
    let selected: Bool
    let hovered: Bool
    let loadImage: (String) async -> String?

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return Theme.Colors.emojiCell
    }

    private var tileSize: CGSize {
        let maximumHeight = metrics.size.extensionGridCellMaxHeight
        guard let layout else { return CGSize(width: width, height: min(width, maximumHeight)) }
        let ratio = layout.aspectRatio.isFinite && layout.aspectRatio > 0 ? layout.aspectRatio : 1
        let boundedRatio = min(max(ratio, 0.25), 4)
        let height = min(width / boundedRatio, maximumHeight)
        return CGSize(width: height * boundedRatio, height: height)
    }

    private func imageSize(in tile: CGSize) -> CGSize {
        let side = min(tile.width, tile.height)
        let available: CGSize
        if let layout {
            let inset = layout.inset.isFinite ? layout.inset : 0
            let padding = min(max(metrics.scaled(inset), 0), side / 4) * 2
            available = CGSize(width: tile.width - padding, height: tile.height - padding)
        } else {
            let edge = max(1, side - metrics.spacing.lg * 2)
            available = CGSize(width: edge, height: edge)
        }
        if case .symbol = item.image.source(for: colorScheme) {
            let size = side * 0.4
            return CGSize(width: size, height: size)
        }
        return available
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.emojiCell, style: .continuous)
        let tile = tileSize
        VStack(spacing: metrics.spacing.xxs) {
            ExtensionImageView(
                image: item.image, bundle: bundle, size: imageSize(in: tile), symbolStyle: .glyph,
                contentMode: layout?.contentMode == .fill ? .fill : .fit, showsPlaceholder: true,
                loadImage: loadImage
            )
            .frame(width: tile.width, height: tile.height)
            .background(fill, in: shape)
            .overlay(alignment: .topTrailing) {
                if let badge = item.badge, !badge.isEmpty {
                    Text(badge)
                        .font(metrics.typography.keyCap)
                        .padding(.horizontal, metrics.spacing.sm)
                        .padding(.vertical, metrics.spacing.xxs)
                        .background(.regularMaterial, in: Capsule())
                        .padding(metrics.spacing.xs)
                }
            }
            .clipShape(shape)
            .overlay {
                if selected { shape.strokeBorder(Theme.Colors.emojiSelectionBorder, lineWidth: 2) }
            }
            .padding(.bottom, metrics.spacing.xxs)
            if let title = item.title {
                Text(title).font(metrics.typography.rowTrailing)
            }
            if let subtitle = item.subtitle {
                Text(subtitle).font(metrics.typography.keyCap).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(width: width)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
