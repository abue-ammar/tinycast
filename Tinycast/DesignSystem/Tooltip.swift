import SwiftUI

private enum TooltipLabel {
    case text(String)
    case keyCaps([String])
}

/// A hover label in Tinycast's own vocabulary, replacing a system `.help()` tooltip.
private struct TooltipModifier: ViewModifier {
    let label: TooltipLabel?
    let alignment: HorizontalAlignment
    let edge: VerticalEdge
    var dismissOnPress = false
    var inPanel = false
    @Environment(\.metrics) private var metrics
    @State private var hovered = false
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onHover {
                hovered = label != nil && $0
                if !hovered { visible = false }
            }
            .task(id: hovered) {
                guard hovered else { return }
                try? await Task.sleep(for: .seconds(Theme.Duration.tooltipDelay))
                guard !Task.isCancelled, hovered else { return }
                withAnimation(.easeOut(duration: Theme.Duration.tooltip)) { visible = true }
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0).onEnded { _ in
                    hovered = false
                    visible = false
                }, isEnabled: dismissOnPress
            )
            .overlay(alignment: Alignment(horizontal: alignment, vertical: side)) {
                if let label, visible {
                    tile(label).allowsHitTesting(false)
                }
            }
    }

    private var side: VerticalAlignment { edge == .top ? .top : .bottom }

    @ViewBuilder private func tile(_ label: TooltipLabel) -> some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.tooltip, style: .continuous)
        let bubble = chip(label)
            .padding(metrics.spacing.xs)
            .background {
                shape.fill(Color(nsColor: .windowBackgroundColor))
                shape.fill(Theme.Colors.controlSurface)
            }
            .fixedSize(horizontal: !inPanel, vertical: true)
        if inPanel {
            TooltipAnchor(
                bubble: bubble.environment(\.metrics, metrics), gap: metrics.spacing.sm, edge: edge,
                maximumWidth: metrics.scaled(320))
        } else {
            bubble
                .shadow(
                    color: Theme.Colors.tooltipShadow, radius: metrics.spacing.xs,
                    y: metrics.spacing.xxs
                )
                .frame(height: 0, alignment: edge == .top ? .bottom : .top)
                .offset(y: edge == .top ? -metrics.spacing.sm : metrics.spacing.sm)
                .transition(.opacity)
        }
    }

    @ViewBuilder private func chip(_ label: TooltipLabel) -> some View {
        switch label {
        case .text(let text):
            Text(text)
                .font(metrics.typography.keyCap)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.horizontal, metrics.spacing.xs)
                .lineLimit(inPanel ? 3 : nil)
                .frame(minHeight: metrics.size.keyCap)
        case .keyCaps(let caps):
            HStack(spacing: metrics.spacing.xxs) {
                ForEach(caps, id: \.self) { KeyCapChip(text: $0, style: .outline) }
            }
        }
    }
}

/// A child panel lets a centered tooltip extend past the edge of a row or its window.
struct TooltipAnchor<Bubble: View>: NSViewRepresentable {
    let bubble: Bubble
    let gap: CGFloat
    let edge: VerticalEdge
    let maximumWidth: CGFloat

    func makeNSView(context: Context) -> AnchorView {
        AnchorView(bubble: bubble)
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.host.rootView = bubble
        view.gap = gap
        view.edge = edge
        view.maximumWidth = maximumWidth
        view.needsLayout = true
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.dismiss()
    }

    final class AnchorView: NSView {
        let host: NSHostingController<Bubble>
        var gap: CGFloat = 0
        var edge: VerticalEdge = .top
        var maximumWidth: CGFloat = 0
        private let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)

        init(bubble: Bubble) {
            host = NSHostingController(rootView: bubble)
            super.init(frame: .zero)
            host.sizingOptions = []
            panel.contentViewController = host
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.animationBehavior = .none
            panel.hasShadow = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            dismiss()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard let window, !bounds.isEmpty else { return }
            let control = window.convertToScreen(convert(bounds, to: nil))
            let screen = window.screen?.visibleFrame
            let width = min(maximumWidth, screen?.width ?? maximumWidth)
            let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
            let origin = TooltipPlacement.origin(
                for: size, control: control, edge: edge, gap: gap, screen: screen)
            panel.setFrame(CGRect(origin: origin, size: size), display: false)
            if panel.parent !== window {
                window.addChildWindow(panel, ordered: .above)
                if window.isVisible { panel.orderFront(nil) }
            }
        }

        func dismiss() {
            guard let parent = panel.parent else { return }
            parent.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }
}

enum TooltipPlacement {
    static func origin(
        for size: CGSize, control: CGRect, edge: VerticalEdge, gap: CGFloat, screen: CGRect?
    ) -> CGPoint {
        let above = control.maxY + gap
        let below = control.minY - gap - size.height
        var point = CGPoint(x: control.midX - size.width / 2, y: edge == .top ? above : below)
        guard let screen else { return point }
        point.x = max(screen.minX, min(point.x, screen.maxX - size.width))
        if point.y < screen.minY { point.y = above }
        if point.y + size.height > screen.maxY { point.y = below }
        point.y = max(screen.minY, min(point.y, screen.maxY - size.height))
        return point
    }
}

extension View {
    func floatingTooltip(_ text: String, edge: VerticalEdge = .top) -> some View {
        modifier(
            TooltipModifier(
                label: .text(text), alignment: .center, edge: edge,
                dismissOnPress: true, inPanel: true))
    }

    /// Align it against a side edge, and hang it `.bottom` from a control at the window's top.
    func tooltip(
        _ text: String?, alignment: HorizontalAlignment = .center, edge: VerticalEdge = .top,
        dismissOnPress: Bool = false
    ) -> some View {
        modifier(
            TooltipModifier(
                label: text.map(TooltipLabel.text), alignment: alignment, edge: edge,
                dismissOnPress: dismissOnPress))
    }

    func tooltip(keyCaps: [String]) -> some View {
        modifier(
            TooltipModifier(
                label: keyCaps.isEmpty ? nil : .keyCaps(keyCaps), alignment: .center, edge: .top))
    }
}
