import SwiftUI

extension LauncherWidget {
    @MainActor func title(in extensions: ExtensionCoordinator) -> String {
        guard case .extensionCommand(let id) = self else { return title }
        return extensions.name(of: id) ?? title
    }

    @MainActor func icon(in extensions: ExtensionCoordinator) -> TileArtwork {
        if case .extensionCommand(let id) = self, let icon = extensions.icon(for: id) { return icon }
        return TileArtwork(symbol: symbol, tint: tint)
    }

    var symbol: String {
        switch self {
        case .weather: "cloud.sun.fill"
        case .flightTracker: "airplane"
        case .agenda: "calendar"
        case .worldClocks: "globe"
        case .notes: "text.page.fill"
        case .aiUsage: "gauge.with.dots.needle.67percent"
        case .chatSessions: "bubble.left.and.bubble.right.fill"
        case .nowPlaying: "music.note"
        case .network: "arrow.up.arrow.down"
        case .memory: "memorychip"
        case .cpu: "cpu"
        case .extensionCommand: "list.bullet"
        }
    }

    var tint: IconTint {
        switch self {
        case .weather, .worldClocks: .cyan
        case .agenda: .red
        case .notes: .yellow
        case .aiUsage, .chatSessions: .indigo
        case .nowPlaying: .pink
        case .flightTracker, .network: .blue
        case .memory: .purple
        case .cpu: .mint
        case .extensionCommand: .indigo
        }
    }
}

extension WidgetLayout {
    static func widthLabel(_ span: Int) -> String {
        (Double(span) / 12).formatted(.percent.precision(.fractionLength(0)))
    }
}

struct WidgetStrip<Content: View>: View {
    @Environment(\.metrics) private var metrics
    let slots: [WidgetLayout.Slot]
    @ViewBuilder let content: (WidgetLayout.Slot) -> Content

    var body: some View {
        GeometryReader { proxy in
            let gap = metrics.spacing.md
            let track = (proxy.size.width + gap) / 12
            HStack(spacing: gap) {
                ForEach(slots) { slot in
                    content(slot)
                        .frame(width: max(0, track * CGFloat(slot.span) - gap))
                }
            }
        }
        .frame(height: metrics.size.widgetRowHeight)
    }
}

struct WidgetRow: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var onScreen = false
    @State private var asleep = false
    let slots: [WidgetLayout.Slot]
    let compact: Bool
    let selected: LauncherWidget?
    let onActions: (LauncherWidget) -> Void

    private var active: Bool {
        palette.isVisible && onScreen && !asleep && palette.mode == .launcher && palette.query.isEmpty
    }

    var body: some View {
        let kinds = active ? Set(slots.map(\.kind)) : []
        let graphs = kinds.filter(\.isGraph)
        let usage = kinds.contains(.aiUsage)
        let media = kinds.contains(.nowPlaying)
        let notes = kinds.contains(.notes) ? widgets.notesSource : nil
        let place = kinds.contains(.weather) ? widgets.settings.weatherPlace : nil
        let flight = kinds.contains(.flightTracker) ? widgets.flightNumber : nil
        let center = NSWorkspace.shared.notificationCenter
        WidgetStrip(slots: slots) { slot in
            WidgetCard(
                slot: slot, selected: selected == slot.kind, active: active, shape: shape(for: slot.kind)
            )
            .contentShape(Rectangle())
            .onRightClick { onActions(slot.kind) }
        }
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .onReceive(center.publisher(for: NSWorkspace.willSleepNotification)) { _ in asleep = true }
        .onReceive(center.publisher(for: NSWorkspace.didWakeNotification)) { _ in asleep = false }
        .task(id: graphs) { await widgets.collect(graphs) }
        .task(id: Load(source: notes, revision: widgets.notesRetry)) {
            if let notes { await widgets.loadNotes(notes) }
        }
        .task(id: Load(source: place, revision: widgets.weatherRetry)) {
            if let place { await widgets.observeWeather(place) }
        }
        .task(id: Load(source: flight, revision: widgets.flightTracker.revision)) {
            if let flight { await widgets.observeFlight(flight, in: .launcher) }
        }
        .task(id: media ? widgets.playerRefresh : nil) {
            if media { await widgets.observePlayer() }
        }
        .onChange(of: notes) { if notes == nil { widgets.clearNotes() } }
        .onChange(of: usage, initial: true) { widgets.setUsageVisible(usage) }
        .onChange(of: media) { if !media { widgets.stopPlayer() } }
        .onDisappear {
            widgets.setUsageVisible(false)
            widgets.stopPlayer()
            widgets.clearNotes()
        }
    }

    private func shape(for kind: LauncherWidget) -> UnevenRoundedRectangle {
        let radius = metrics.radius.row
        let outer = compact ? metrics.radius.panel - metrics.spacing.md : radius
        return UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: slots.first?.kind == kind ? outer : radius,
            bottomTrailingRadius: slots.last?.kind == kind ? outer : radius,
            topTrailingRadius: radius, style: .continuous)
    }

    private struct Load<Source: Equatable>: Equatable {
        let source: Source?
        let revision: Int
    }
}

private struct WidgetCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var hover = false
    let slot: WidgetLayout.Slot
    let selected: Bool
    let active: Bool
    let shape: UnevenRoundedRectangle
    private var kind: LauncherWidget { slot.kind }

    var body: some View {
        let count = widgets.pageCount(kind)
        HStack(spacing: metrics.spacing.xs) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            if count > 1 {
                WidgetPager(count: count, page: widgets.pageIndex(kind, count: count)) {
                    widgets.page(kind, by: $0)
                }
            }
        }
        .font(metrics.typography.rowTrailing)
        .lineLimit(1)
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.vertical, metrics.spacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            selected ? Theme.Colors.selection : hover ? Theme.Colors.controlSurface : Theme.Colors.emojiCell,
            in: shape
        )
        .overlay {
            shape.strokeBorder(selected ? Theme.Colors.emojiHoverBorder : .clear).allowsHitTesting(false)
        }
        .armedHover($hover)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(widgets.title(for: kind))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityActions {
            if kind.hasPrimaryAction(player: widgets.player) {
                Button(widgets.primaryTitle(kind)) { widgets.activate(kind) }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let setup = widgets.setup(for: kind) {
            WidgetPlaceholder(kind: kind, status: setup.status)
        } else {
            switch kind {
            case .extensionCommand(let id):
                if let session = widgets.extensionWidget(id) {
                    ExtensionWidgetCard(kind: kind, session: session, active: active)
                        .id(ObjectIdentifier(session))
                }
            case .weather: WeatherCard(active: active)
            case .flightTracker: FlightCard(span: slot.span)
            case .agenda: AgendaCard()
            case .worldClocks: ClockCard(active: active)
            case .chatSessions, .notes: RecentItemsCard(kind: kind, span: slot.span)
            case .aiUsage: UsageCard()
            case .nowPlaying: PlayerCard(active: active, span: slot.span)
            case .network, .memory, .cpu:
                WidgetGraph(kind: kind, points: widgets.history.points, span: slot.span)
                    .contentShape(Rectangle()).onTapGesture { widgets.activate(kind) }
            }
        }
    }
}

private struct WidgetPager: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    let count: Int
    let page: Int
    let turn: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            arrow(-1)
            arrow(1)
        }
        .frame(width: metrics.scaled(16))
        .overlay {
            VStack(spacing: metrics.spacing.xs) {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(Theme.Colors.textPrimary)
                        .opacity(index == page ? 0.95 : contrast == .increased ? 0.4 : 0.2)
                        .frame(width: metrics.scaled(3), height: metrics.scaled(3))
                }
            }
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .armedHover($hovered)
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(verbatim: "\(page + 1) / \(count)"))
    }

    private func arrow(_ direction: Int) -> some View {
        let forward = direction > 0
        return Button {
            turn(direction)
        } label: {
            SymbolImage(name: forward ? "chevron.down" : "chevron.up", size: metrics.scaled(9))
                .opacity(hovered ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: forward ? .bottom : .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(forward ? Text("Next Page") : Text("Previous Page"))
        .accessibilityValue(Text(verbatim: "\(page + 1) / \(count)"))
    }
}
