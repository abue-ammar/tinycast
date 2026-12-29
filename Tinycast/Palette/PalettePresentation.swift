import Foundation

enum PalettePresentation {
    case compactBar, compactWidgets, expanded

    static func resolve(
        compactMode: Bool, mode: PaletteMode, forceExpanded: Bool, query: String,
        showCompactWidgets: @autoclosure () -> Bool
    ) -> Self {
        guard compactMode, mode == .launcher, !forceExpanded, query.allSatisfy(\.isWhitespace) else {
            return .expanded
        }
        guard showCompactWidgets() else { return .compactBar }
        return query.isEmpty ? .compactWidgets : .expanded
    }

    var renderingOutset: CGFloat { self == .compactBar ? Theme.Size.paletteGlassOutset : 0 }

    func height(in metrics: InterfaceMetrics) -> CGFloat {
        switch self {
        case .compactBar: metrics.size.compactHeight
        case .compactWidgets:
            metrics.collectionTopInset(includesHeader: true, firstIsSection: false)
                + metrics.size.widgetRowHeight + metrics.spacing.md
        case .expanded: metrics.size.panelHeight
        }
    }

    func selectedWidget(_ selected: LauncherWidget?, in slots: [WidgetLayout.Slot]) -> LauncherWidget? {
        guard self != .compactBar else { return nil }
        if let selected, slots.contains(where: { $0.kind == selected }) { return selected }
        // Compact search has no selection until the user enters the row.
        return self == .expanded ? slots.first?.kind : nil
    }
}
