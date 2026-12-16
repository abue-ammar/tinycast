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
        if inPanel, case .text(let text) = label {
            TooltipAnchor(text: text, edge: edge, metrics: metrics)
        } else {
            let shape = RoundedRectangle(cornerRadius: metrics.radius.tooltip, style: .continuous)
            chip(label)
                .padding(metrics.spacing.xs)
                .background {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                    shape.fill(Theme.Colors.controlSurface)
                }
                .fixedSize()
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
                .frame(minHeight: metrics.size.keyCap)
        case .keyCaps(let caps):
            HStack(spacing: metrics.spacing.xxs) {
                ForEach(caps, id: \.self) { KeyCapChip(text: $0, style: .outline) }
            }
        }
    }
}

/// A child panel lets a centered tooltip extend past the edge of a row or its window.
struct TooltipAnchor: NSViewRepresentable, Equatable {
    let text: String
    let edge: VerticalEdge
    let metrics: InterfaceMetrics

    func makeNSView(context: Context) -> AnchorView { AnchorView(frame: .zero) }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.update(self)
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.dismiss()
    }

    final class AnchorView: NSView {
        private var tip: TooltipAnchor?
        private let bubble = Bubble(frame: .zero)
        private let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)

        override init(frame: CGRect) {
            super.init(frame: frame)
            panel.contentView = bubble
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.animationBehavior = .none
            panel.hasShadow = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func update(_ tip: TooltipAnchor) {
            guard self.tip != tip else { return }
            self.tip = tip
            bubble.configure(tip)
            needsLayout = true
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            dismiss()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard let tip, let window, !bounds.isEmpty else { return }
            let control = window.convertToScreen(convert(bounds, to: nil))
            let size = bubble.intrinsicContentSize
            let origin = TooltipPlacement.origin(
                for: size, control: control, edge: tip.edge, gap: tip.metrics.spacing.sm,
                screen: window.screen?.visibleFrame)
            let frame = CGRect(origin: origin, size: size)
            if panel.frame != frame { panel.setFrame(frame, display: false) }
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

    // Hosting a second SwiftUI tree here can invalidate window constraints during the same pass.
    private final class Bubble: NSView {
        private let label = NSTextField(wrappingLabelWithString: "")
        private var metrics = InterfaceMetrics.standard

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.maximumNumberOfLines = 3
            label.textColor = NSColor(Theme.Colors.textSecondary)
            label.isSelectable = false
            addSubview(label)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func configure(_ tip: TooltipAnchor) {
            metrics = tip.metrics
            label.stringValue = tip.text
            label.font = metrics.typography.textNSFont(.caption1)
            label.preferredMaxLayoutWidth = metrics.scaled(320) - 2 * metrics.spacing.md
            invalidateIntrinsicContentSize()
            needsLayout = true
            needsDisplay = true
        }

        override var intrinsicContentSize: CGSize {
            let size = label.intrinsicContentSize
            return CGSize(
                width: ceil(size.width) + 2 * metrics.spacing.md,
                height: max(ceil(size.height), metrics.size.keyCap) + 2 * metrics.spacing.xs)
        }

        override func layout() {
            super.layout()
            let height = ceil(label.intrinsicContentSize.height)
            label.frame = NSRect(
                x: metrics.spacing.md, y: (bounds.height - height) / 2,
                width: max(0, bounds.width - 2 * metrics.spacing.md), height: height)
        }

        override func draw(_ dirtyRect: NSRect) {
            let radius = metrics.radius.tooltip
            let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            NSColor.windowBackgroundColor.setFill()
            shape.fill()
            NSColor(Theme.Colors.controlSurface).setFill()
            shape.fill()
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
