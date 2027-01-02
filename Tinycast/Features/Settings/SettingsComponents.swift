import AppKit
import SwiftUI

// The few pieces more than one Settings pane or editor needs; everything else stays feature-owned.

struct SettingsTabIcon: View {
    let tab: SettingsTab
    var size = Theme.Size.settingsRowIcon

    var body: some View {
        IconTile(symbol: tab.systemImage, tint: tab.tint)
            .frame(width: size, height: size)
    }
}

struct SettingsSymbolTile: View {
    enum Scale {
        /// An app icon's body size, so it matches the app icons in other lists.
        case row
        /// A feature switch's size, for a row that leads with a title and a subtitle.
        case feature
    }

    let symbol: String
    let tint: IconTint
    var scale = Scale.row

    var body: some View {
        Group {
            switch scale {
            case .row:
                IconTile(symbol: symbol, tint: tint, extent: IconCache.appIconBody)
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
            case .feature:
                IconTile(symbol: symbol, tint: tint)
                    .frame(
                        width: SettingsListMetrics.featureIconSize,
                        height: SettingsListMetrics.featureIconSize)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SettingsInfoRow: View {
    let title: String
    let symbol: String
    let tint: IconTint
    let detail: String?

    var body: some View {
        LabeledContent {
            if let detail {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .help(detail)
                    .accessibilityLabel(detail)
            }
        } label: {
            Label {
                Text(title)
            } icon: {
                SettingsSymbolTile(symbol: symbol, tint: tint)
            }
        }
    }
}

struct SettingsFeatureToggleLabel: View {
    let anchor: SettingsAnchor
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            SettingsTabIcon(tab: anchor.tab, size: SettingsListMetrics.featureIconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                SettingsRowTitle(anchor, title)
                    .fontWeight(.semibold)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Not `LabeledContent`: its selectable text field eats the taps a `ShortcutRecorder` needs.
struct SettingsRow<Icon: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    var subtitleLineLimit = 1
    var alignment: VerticalAlignment = .center
    /// Set when a search result points at this row, so its title can carry the pulse.
    var searchTarget: SettingsTarget?
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: alignment, spacing: Theme.Spacing.lg) {
            icon
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Group {
                    if let searchTarget {
                        Text(title).settingsSearchHighlight(searchTarget)
                    } else {
                        Text(title)
                    }
                }
                .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(subtitleLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                        .truncationMode(.middle)
                        .help(subtitle)
                }
            }
            Spacer(minLength: Theme.Spacing.lg)
            trailing
        }
    }
}

enum SettingsListMetrics {
    static let iconSize = (Theme.Size.settingsRowIcon / IconCache.appIconBody).rounded()
    static let featureIconSize = Theme.Size.settingsRowIcon * 1.5
}

extension SettingsRow where Icon == EmptyView {
    init(
        title: String, subtitle: String? = nil, subtitleLineLimit: Int = 1,
        alignment: VerticalAlignment = .center,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(
            title: title, subtitle: subtitle, subtitleLineLimit: subtitleLineLimit,
            alignment: alignment, icon: { EmptyView() },
            trailing: trailing)
    }

    /// A fixed row a search result lands on, so its title is always Tinycast's own text.
    init(
        title: LocalizedStringResource, subtitle: String? = nil, subtitleLineLimit: Int = 1,
        alignment: VerticalAlignment = .center, anchor: SettingsAnchor,
        @ViewBuilder trailing: () -> Trailing
    ) {
        let title = title.resolved()
        self.init(
            title: title, subtitle: subtitle,
            subtitleLineLimit: subtitleLineLimit, alignment: alignment, searchTarget: .row(anchor, title),
            icon: { EmptyView() }, trailing: trailing)
    }
}

struct SettingsScopeRow: View {
    let scope: String
    let path: String
    let isMissing: Bool
    let onRemove: () -> Void

    private var isFolder: Bool { (path as NSString).pathExtension != "app" }

    var body: some View {
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                if isMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("This location no longer exists.")
                }
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(scope)")
            }
        } label: {
            HStack {
                Image(nsImage: IconCache.icon(forFile: path))
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.high)
                    .id(IconCache.style.generation)
                    .frame(
                        width: SettingsListMetrics.iconSize
                            - (isFolder ? Theme.Spacing.xxs + 1 : 0),
                        height: SettingsListMetrics.iconSize - (isFolder ? 1 : 0)
                    )
                    .frame(
                        width: SettingsListMetrics.iconSize,
                        height: SettingsListMetrics.iconSize
                    )
                    .accessibilityHidden(true)
                Text(scope)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isMissing ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
            }
        }
    }
}

extension View {
    func settingsOptionSegment(isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
        return
            self
            .frame(
                width: Theme.Size.settingsControlHeight,
                height: Theme.Size.settingsControlHeight
            )
            .contentShape(shape)
            .background {
                shape.fill(isSelected ? Theme.Colors.controlSurface : Color.clear)
            }
    }

    /// Dims as well as disables; `.disabled` alone leaves the title at full strength.
    func settingsEnabled(_ isEnabled: Bool) -> some View {
        disabled(!isEnabled).opacity(isEnabled ? 1 : 0.45)
    }

    func settingsEditorTextField() -> some View {
        modifier(SettingsEditorTextField())
    }

    func settingsEditorTextArea(height: CGFloat) -> some View {
        modifier(SettingsEditorTextArea(height: height))
    }

    /// `controlsOnGlass: false` draws the glass behind, so a control keeps its accent colour.
    func settingsEditorPanelSurface(controlsOnGlass: Bool = true) -> some View {
        modifier(SettingsEditorPanelSurface(controlsOnGlass: controlsOnGlass))
    }
}

struct SettingsEditorHeader: View {
    let title: LocalizedStringResource
    var subtitle: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title)
                .font(Theme.Typography.panelTitle)
            if let subtitle {
                Text(subtitle)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsEditorField<Content: View>: View {
    let title: LocalizedStringResource
    var labelFont: Font?
    @ViewBuilder var content: Content

    init(
        _ title: LocalizedStringResource, labelFont: Font? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.labelFont = labelFont
        self.content = content()
    }

    var body: some View {
        LabeledContent {
            content
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } label: {
            Text(title).font(labelFont)
        }
    }
}

private struct SettingsEditorTextField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, Theme.Spacing.lg)
            .frame(height: Theme.Size.dialogButtonHeight)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(Theme.Colors.controlSurface))
    }
}

private struct SettingsEditorTextArea: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .padding(Theme.Spacing.sm)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(Theme.Colors.controlSurface))
    }
}

private struct SettingsEditorPanelSurface: ViewModifier {
    let controlsOnGlass: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
        // In front of the glass: a glass fill is hit-testable and would hide a handle behind it.
        let draggable = content.background(WindowDragBackground())
        if controlsOnGlass {
            draggable
                .background(Theme.Colors.panelScrim, in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            draggable
                .background(Theme.Colors.panelScrim, in: shape)
                .background { Color.clear.glassEffect(.regular, in: shape) }
        }
    }
}

struct FeatureSwitchSection: View {
    let anchor: SettingsAnchor
    let enableTitle: LocalizedStringResource
    var enableSubtitle: LocalizedStringResource?
    @Binding var isEnabled: Bool
    @Binding var showsInLauncher: Bool
    var launcherTitle: SettingsRowTitle?
    var showsIcon = false
    var showsHeader = true

    var body: some View {
        if showsHeader {
            section
        } else {
            section.settingsAnchor(anchor)
        }
    }

    private var section: some View {
        Section {
            Toggle(isOn: $isEnabled) {
                if showsIcon, let enableSubtitle {
                    SettingsFeatureToggleLabel(
                        anchor: anchor, title: enableTitle, subtitle: enableSubtitle)
                } else {
                    SettingsRowTitle(anchor, enableTitle)
                    if let enableSubtitle { Text(enableSubtitle) }
                }
            }
            Toggle(isOn: $showsInLauncher) {
                if let launcherTitle { launcherTitle } else { Text("Show in launcher") }
            }
            .settingsEnabled(isEnabled)
        } header: {
            if showsHeader { SettingsSectionHeader(anchor) }
        }
    }
}

/// The app and Store pickers share the same search field and scrolling list.
struct SettingsPickerList<Header: View, Rows: View>: View {
    let prompt: LocalizedStringResource
    @Binding var query: String
    var visibleRows: Int?
    var searchInset = Theme.Spacing.md
    @ViewBuilder let header: () -> Header
    @ViewBuilder let rows: () -> Rows
    @FocusState private var focused: Bool

    private var listHeight: CGFloat? {
        guard let visibleRows else { return nil }
        let height = Theme.Size.settingsRowIcon + 2 * Theme.Spacing.sm
        return height * CGFloat(visibleRows) + Theme.Size.menuRowSpacing * CGFloat(visibleRows - 1)
            + Theme.Spacing.sm * 2
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("", text: $query, prompt: Text(prompt))
                .labelsHidden()
                .focused($focused)
                .padding(.horizontal, searchInset)
                .padding(.vertical, Theme.Spacing.md)
            Divider()
            header()
            ScrollView {
                LazyVStack(spacing: Theme.Size.menuRowSpacing, content: rows)
                    .padding(Theme.Spacing.sm)
            }
            .frame(height: listHeight)
        }
        .frame(width: Theme.Size.settingsPickerWidth)
        .task {
            await Task.yield()
            if !Task.isCancelled { focused = true }
        }
    }
}

struct SettingsPickerRow<Icon: View>: View {
    let title: String
    var checked = false
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.lg) {
                icon().frame(width: Theme.Size.settingsRowIcon, height: Theme.Size.settingsRowIcon)
                    .accessibilityHidden(true)
                Text(verbatim: title).lineLimit(1)
                Spacer(minLength: 0)
                if checked { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.tint) }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// The filter row above a long list, shaped like a search field rather than a form text field.
struct SettingsFilterField: View {
    let prompt: LocalizedStringResource
    @Binding var query: String
    /// The plain field has no bezel: without this only the glyphs are a target.
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            // `prompt:` + `labelsHidden`, or the form makes the placeholder a left-column heading.
            TextField("", text: $query, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused($focused)
                .pointerStyle(.horizontalText)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .contentShape(.rect)
        .onTapGesture { focused = true }
    }
}
