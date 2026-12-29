import SwiftUI

enum PopoverMenuIcon: Sendable {
    case symbol(String)
    case asset(String)
    case file(path: String)
    /// A picture file drawn as the icon itself; the stamp retires a bitmap the file has outgrown.
    case image(path: String, stamp: Int)
    /// A picture's own preview, decoded once per id: a staged file's row shows what it removes.
    case thumbnail(id: UUID, data: Data)
    case custom(@MainActor (CGFloat) -> AnyView)
    /// No glyph and no slot: a run of rows under one repeated icon says more without it.
    case blank

    static func paste(_ target: PasteTarget?, fallback: String) -> PopoverMenuIcon {
        guard let path = target?.iconPath else { return .symbol(fallback) }
        return .file(path: path)
    }
}

struct PopoverMenuItem {
    struct Submenu {
        let id: String
        let content: PopoverMenuContent
    }

    let title: String
    let icon: PopoverMenuIcon
    let isLoading: Bool
    let isEnabled: Bool
    var sectionTitle: String?
    var startsSection: Bool
    var shortcut: String?
    /// A value the row states rather than a chord it runs — what a "Copy as" row copies.
    var detail: String?
    var isDestructive: Bool = false
    let isCurrent: Bool
    let submenu: Submenu?
    let action: () -> Void

    /// What the keyboard and pointer may land on; a loading or disabled row only states itself.
    var isSelectable: Bool { isEnabled && !isLoading }

    init(
        title: String, icon: PopoverMenuIcon, isLoading: Bool = false, isEnabled: Bool = true,
        sectionTitle: String? = nil, startsSection: Bool = false, shortcut: String? = nil,
        detail: String? = nil, isDestructive: Bool = false, isCurrent: Bool = false, submenu: Submenu? = nil,
        action: @escaping () -> Void = {}
    ) {
        self.title = title
        self.icon = icon
        self.isLoading = isLoading
        self.isEnabled = isEnabled
        self.sectionTitle = sectionTitle
        self.startsSection = startsSection
        self.shortcut = shortcut
        self.detail = detail
        self.isDestructive = isDestructive
        self.isCurrent = isCurrent
        self.submenu = submenu
        self.action = action
    }

    init(
        title: String, systemImage: String, isLoading: Bool = false, isEnabled: Bool = true,
        sectionTitle: String? = nil, startsSection: Bool = false, shortcut: String? = nil,
        isDestructive: Bool = false, action: @escaping () -> Void
    ) {
        self.init(
            title: title, icon: .symbol(systemImage), isLoading: isLoading, isEnabled: isEnabled,
            sectionTitle: sectionTitle, startsSection: startsSection, shortcut: shortcut,
            isDestructive: isDestructive, action: action)
    }
}

/// A menu's header and rows, built once and consumed by render and keyboard alike.
struct PopoverMenuContent {
    var header: String?
    let items: [PopoverMenuItem]
    var keepsOpen = false

    func submenu(at path: [String]) -> Self? {
        var content = self
        for id in path {
            let matches = content.items.filter { $0.isSelectable && $0.submenu?.id == id }
            guard matches.count == 1, let next = matches.first?.submenu else { return nil }
            content = next.content
        }
        return content
    }
}

/// The palette's own menu, hosted by `MenuPanelController` in a window of its own.
struct PopoverMenu: View {
    enum Attachment {
        case none
        case bottomLeading
        case bottomTrailing
    }

    struct Search {
        enum Placement {
            case top
            case bottom
        }

        let placeholder: String
        let placement: Placement
    }

    struct SurfaceShape: Shape {
        let attachment: Attachment
        let radius: CGFloat
        let attachedRadius: CGFloat

        func path(in rect: CGRect) -> Path {
            UnevenRoundedRectangle(
                topLeadingRadius: radius,
                bottomLeadingRadius: attachment == .bottomLeading ? attachedRadius : radius,
                bottomTrailingRadius: attachment == .bottomTrailing ? attachedRadius : radius,
                topTrailingRadius: radius,
                style: .continuous
            ).path(in: rect)
        }
    }

    var header: String?
    let items: [PopoverMenuItem]
    @Binding var selection: Int
    /// Fixed, never intrinsic: a width tracking the longest row would jitter as rows change.
    var width: CGFloat?
    var visibleRows: CGFloat?
    let onActivate: (Int) -> Void
    var attachment = Attachment.none
    let search: Search
    var extraRowsHeight: CGFloat = 0
    var onBack: (() -> Void)?

    /// The palette arms this only once the pointer has moved of its own accord.
    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @Environment(\.displayScale) private var displayScale
    @FocusState private var searchFocused: Bool
    /// Set by the pointer so the reveal can tell its own move from a keyboard one.
    @State private var pointerSelection: Int?

    private var listInset: CGFloat { metrics.spacing.md }
    /// One device pixel: a point-wide rule reads heavy against the glass.
    private var hairline: CGFloat { 1 / displayScale }
    var body: some View {
        let shape = SurfaceShape(
            attachment: attachment, radius: metrics.radius.menuPanel,
            attachedRadius: metrics.size.menuButton / 2)
        surfaceContent
            .frame(width: width ?? metrics.size.actionMenuWidth)
            .glassEffect(.regular, in: shape)
            .clipShape(shape)
    }

    private var surfaceContent: some View {
        VStack(spacing: 0) {
            if search.placement == .top {
                searchField
                searchSeparator
            }
            menuContent
            if search.placement == .bottom {
                searchSeparator
                searchField
            }
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        if items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if let header {
                    headerLabel(header)
                    Color.clear.frame(height: metrics.size.menuRowSpacing)
                }
                Text("No Results")
                    .font(metrics.typography.menuRow)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.size.menuRowHeight)
            }
            .padding(listInset)
        } else {
            rows
        }
    }

    private var searchField: some View {
        @Bindable var palette = palette
        let placeholder = search.placeholder
        return TextField("", text: $palette.menuQuery)
            .textFieldStyle(.plain)
            .font(metrics.typography.menuRow)
            .foregroundStyle(Theme.Colors.textPrimary)
            .tint(Theme.Colors.textPrimary)
            .focused($searchFocused)
            .lineLimit(1)
            .clipped()
            .background(alignment: .leading) {
                if palette.menuQuery.isEmpty {
                    Text(placeholder)
                        .font(metrics.typography.menuRow)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, metrics.spacing.xl + metrics.spacing.sm)
            .frame(height: metrics.size.menuRowHeight)
            .offset(y: search.placement == .bottom ? -metrics.spacing.xxs / 2 : 0)
            .padding(.vertical, metrics.spacing.xxs / 2)
            .accessibilityLabel(placeholder)
            .onAppear { searchFocused = true }
    }

    private var searchSeparator: some View {
        Rectangle()
            .fill(Theme.Colors.separator)
            .frame(height: hairline)
            .accessibilityHidden(true)
    }

    private func headerLabel(_ text: String) -> some View {
        Group {
            if let onBack {
                Button(action: onBack) {
                    HStack(spacing: metrics.spacing.xs) {
                        SymbolImage(
                            name: "chevron.left", size: metrics.scaled(Theme.Typography.menuSymbolSize)
                        )
                        .accessibilityHidden(true)
                        Text(text)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Back"))
                .accessibilityValue(Text(text))
            } else {
                Text(text)
            }
        }
        .font(metrics.typography.sectionHeader)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(height: metrics.size.menuSectionHeader, alignment: .leading)
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.top, metrics.spacing.xs)
        .padding(.bottom, metrics.spacing.xs / 2)
    }

    /// The title and rows move as one surface, while row IDs still drive keyboard reveal.
    private var rows: some View {
        let extent = listExtent
        return ScrollViewReader { proxy in
            ScrollView {
                // Lazy: a model menu runs to hundreds of rows, and only the viewport's are seen.
                LazyVStack(alignment: .leading, spacing: 0) {
                    // Index-as-id is stable: a menu's rows never reorder while it is open.
                    ForEach(items.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 0) {
                            // In the first row's target, so revealing that row brings the title.
                            if index == 0, let header {
                                headerLabel(header)
                                Color.clear.frame(height: metrics.size.menuRowSpacing)
                            }
                            rowBoundary(before: index)
                            VStack(alignment: .leading, spacing: 0) {
                                if let sectionTitle = items[index].sectionTitle {
                                    sectionLabel(sectionTitle, isFirst: index == 0)
                                }
                                PopoverMenuRow(
                                    item: items[index],
                                    selected: index == selection && items[index].isSelectable
                                ) {
                                    onActivate(index)
                                }
                            }
                            .onContinuousHover { if case .active = $0 { hover(index) } }
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, listInset)
            }
            // A margin, not padding: a revealed end row keeps its inset, never meeting the edge.
            .contentMargins(.vertical, listInset, for: .scrollContent)
            .frame(height: extent.viewport + listInset * 2)
            // `never`, not `hidden`: hidden still lets AppKit claim the scroller's gutter.
            .scrollIndicators(.never)
            .scrollBounceBehavior(extent.content > extent.viewport ? .always : .basedOnSize)
            // The hosting view outlives a presentation, so a fresh one must not inherit the offset.
            .id(palette.menuPresentationToken)
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) {
                let byPointer = pointerSelection == selection
                pointerSelection = nil
                guard !byPointer else { return }
                proxy.scrollTo(selection)
            }
        }
    }

    @ViewBuilder
    private func rowBoundary(before index: Int) -> some View {
        if index > 0, items[index].startsSection {
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: hairline)
                .padding(.horizontal, metrics.spacing.md)
                // The list inset, so a row sits as far from this hairline as from the search one.
                .padding(.vertical, listInset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else if index > 0 {
            Color.clear.frame(height: metrics.size.menuRowSpacing)
        }
    }

    /// The default cap ends mid-row, never on a separator or section title.
    private var listExtent: (content: CGFloat, viewport: CGFloat) {
        let rowHeight = metrics.size.menuRowHeight
        let rowsMaxHeight =
            visibleRows.map {
                ($0 * (rowHeight + metrics.size.menuRowSpacing)).rounded()
            } ?? metrics.size.menuRowsMaxHeight
        let capacity = rowsMaxHeight + headerExtent
        var offset = headerExtent
        var fold: CGFloat = 0
        for (index, item) in items.enumerated() {
            if index > 0 {
                offset += item.startsSection ? listInset * 2 + hairline : metrics.size.menuRowSpacing
            }
            if item.sectionTitle != nil {
                offset += metrics.size.menuSectionHeader + metrics.spacing.xxs
                if index > 0 { offset += metrics.spacing.md }
            }
            let midRow = (offset + rowHeight / 2).rounded(.down)
            if midRow <= capacity { fold = midRow }
            offset += rowHeight
        }
        return (offset, offset > capacity ? min(offset, fold + extraRowsHeight) : offset)
    }

    private var headerExtent: CGFloat {
        guard header != nil else { return 0 }
        return metrics.size.menuSectionHeader + metrics.spacing.xs * 1.5
            + metrics.size.menuRowSpacing
    }

    /// Tighter below than above, so a header belongs to the rows under it, not between two groups.
    private func sectionLabel(_ title: String, isFirst: Bool) -> some View {
        Text(title)
            .font(metrics.typography.sectionHeader)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(
                maxWidth: .infinity, minHeight: metrics.size.menuSectionHeader,
                maxHeight: metrics.size.menuSectionHeader, alignment: .leading
            )
            // `md`, matching a row's own inset, so header and icon share one edge.
            .padding(.horizontal, metrics.spacing.md)
            .padding(.top, isFirst ? 0 : metrics.spacing.md)
            .padding(.bottom, metrics.spacing.xxs)
    }

    /// Armed only once the pointer has moved of its own accord, so a scroll past it lights nothing.
    private func hover(_ index: Int) {
        guard palette.hoverHighlightArmed, items[index].isSelectable, index != selection else {
            return
        }
        pointerSelection = index
        selection = index
    }
}

/// One menu row; highlight is selection-driven, so only one row is ever active.
private struct PopoverMenuRow: View {
    let item: PopoverMenuItem
    let selected: Bool
    let onActivate: () -> Void
    @Environment(\.metrics) private var metrics
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(role: item.isDestructive ? .destructive : nil, action: onActivate) {
            HStack(spacing: metrics.spacing.md) {
                if item.isLoading {
                    Spacer()
                    ProgressView().accessibilityLabel(item.title)
                        .controlSize(.small)
                        .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                } else {
                    switch item.icon {
                    case .blank:
                        EmptyView()
                    case .symbol(let name):
                        Image(systemName: SystemSymbolName.resolve(name, isDark: colorScheme == .dark))
                            .font(
                                .system(
                                    size: metrics.scaled(Theme.Typography.menuSymbolSize),
                                    weight: Theme.Typography.menuSymbolWeight)
                            )
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(
                                item.isDestructive ? Color.red : Theme.Colors.menuSymbol
                            )
                            .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(item.isDestructive ? Color.red : Color.secondary)
                            .frame(width: metrics.size.menuBrandIcon, height: metrics.size.menuBrandIcon)
                            .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                    case .file(let path):
                        MenuFileIcon(path: path).id(path)
                    case .image(let path, let stamp):
                        EntryIconView(source: .image(path: path, stamp: stamp))
                            .id(path)
                            .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                    case .thumbnail(let id, let data):
                        MenuThumbnail(id: id, data: data)
                    case .custom(let view):
                        view(metrics.size.menuIcon)
                    }
                    Text(item.title)
                        .font(metrics.typography.menuRow)
                        .foregroundStyle(item.isDestructive ? Color.red : Color.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: metrics.spacing.sm)
                if let detail = item.detail {
                    Text(detail)
                        // Smaller than the title it trails: a stated value, not a second label.
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        // A notation opens with what identifies it, so the tail is what can go.
                        .truncationMode(.tail)
                }
                if let shortcut = item.shortcut {
                    HStack(spacing: metrics.spacing.xxs) {
                        ForEach(Array(shortcut.enumerated()), id: \.offset) { _, glyph in
                            KeyCapChip(text: String(glyph), style: .outline)
                        }
                    }
                }
                if item.submenu != nil {
                    SymbolImage(name: "chevron.right", size: metrics.scaled(Theme.Typography.menuSymbolSize))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                if item.isCurrent {
                    SymbolImage(name: "checkmark", size: metrics.scaled(Theme.Typography.menuSymbolSize))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, metrics.spacing.md)
            // Stated, not padded: the height maths above counts rows, so a row is one exact height.
            .frame(
                maxWidth: .infinity, minHeight: metrics.size.menuRowHeight,
                maxHeight: metrics.size.menuRowHeight, alignment: .leading
            )
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: metrics.radius.menuRow, style: .continuous)
                    .fill(selected ? Theme.Colors.menuHover : Color.clear)
            )
            .opacity(item.isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!item.isSelectable)
        .accessibilityValue(item.isCurrent ? Text("Current") : Text(verbatim: ""))
        .accessibilityHint(item.submenu != nil ? Text("Opens a list of choices") : Text(verbatim: ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A menu row's picture, cropped to the icon slot; the task keys on the id, so a redraw reuses it.
struct MenuThumbnail: View {
    let id: UUID
    let data: Data
    @State private var image: NSImage?
    @Environment(\.metrics) private var metrics

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Color.clear
            }
        }
        .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous))
        .task(id: id) { image = NSImage(data: data) }
    }
}

/// A menu row's app icon, seeded warm so the paste target paints on the first frame.
struct MenuFileIcon: View {
    let path: String
    @State private var image: NSImage?
    @Environment(\.metrics) private var metrics

    init(path: String) {
        self.path = path
        _image = State(initialValue: IconCache.cached(forFile: path))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
        .task(id: IconRequest(path)) {
            guard image == nil else { return }
            image = await IconCache.loadAsync(forFile: path)
        }
    }
}
