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
    let pageEnd: ExtensionPageTrigger?
    let loadImage: (String) async -> String?

    private enum Element: Identifiable {
        case header(section: Int, title: String)
        /// `start` is its first cell's flat selection index.
        case row(id: String, start: Int, items: [ExtensionUI.Grid.Item])

        var id: String {
            switch self {
            case .header(let section, _): "header-\(section)"
            case .row(let id, _, _): id
            }
        }
    }

    /// Rows, not cells, are the scroll targets. See docs/features/emoji.md#rendering.
    private var elements: [Element] {
        var elements: [Element] = []
        var start = 0
        for (section, content) in grid.sections.enumerated() {
            if let title = content.title { elements.append(.header(section: section, title: title)) }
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
        let restoredRow = restoredRow(in: elements)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(elements) { element in
                        switch element {
                        case .header(_, let title):
                            SectionHeader(title: title, isFirst: element.id == elements.first?.id)
                                .padding(.horizontal, -metrics.spacing.md)
                        case .row(_, let start, let items):
                            ExtensionGridRow(
                                items: items, columns: grid.columnCount, bundle: bundle,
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
                .padding(.top, metrics.spacing.xs)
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
                    item: item, bundle: bundle, width: cellWidth, selected: column == selected,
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
    let item: ExtensionUI.Grid.Item
    let bundle: ExtensionBundle?
    let width: CGFloat
    let selected: Bool
    let hovered: Bool
    let loadImage: (String) async -> String?

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return Theme.Colors.emojiCell
    }

    private var height: CGFloat { min(width, metrics.size.extensionGridCellMaxHeight) }

    private var imageSide: CGFloat {
        switch item.image.source {
        case .symbol: height * 0.4
        case .asset, .dataFile, .deferred, .fileIcon: height - metrics.spacing.lg * 2
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.emojiCell, style: .continuous)
        VStack(spacing: metrics.spacing.xxs) {
            ExtensionImageView(
                image: item.image, bundle: bundle, side: imageSide, symbolStyle: .glyph, loadImage: loadImage
            )
            .frame(width: width, height: height)
            .background(fill, in: shape)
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
    }
}
