import SwiftUI

extension View {
    /// Pointer handling for a row of equal cells. See docs/features/emoji.md#rendering.
    func gridRowInteraction(
        cells: Int, cellWidth: CGFloat, spacing: CGFloat, hovered: Binding<Int?>,
        onSelect: @escaping (Int) -> Void, onActivate: @escaping (Int) -> Void,
        onActions: @escaping (Int) -> Void
    ) -> some View {
        modifier(
            GridRowInteraction(
                cells: cells, cellWidth: cellWidth, spacing: spacing, hovered: hovered,
                onSelect: onSelect, onActivate: onActivate, onActions: onActions))
    }
}

private struct GridRowInteraction: ViewModifier {
    @Environment(PaletteState.self) private var palette
    let cells: Int
    let cellWidth: CGFloat
    let spacing: CGFloat
    @Binding var hovered: Int?
    let onSelect: (Int) -> Void
    let onActivate: (Int) -> Void
    let onActions: (Int) -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            // Single tap selects; the double tap's activation rides along as a simultaneous gesture.
            .gesture(
                SpatialTapGesture().onEnded { value in
                    if let column = column(at: value.location) { onSelect(column) }
                }
            )
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { value in
                    guard let column = column(at: value.location) else { return }
                    onSelect(column)
                    onActivate(column)
                }
            )
            .onRightClick { point in
                if let column = column(at: point) { onActions(column) }
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    hovered = palette.hoverHighlightArmed ? column(at: point) : nil
                case .ended:
                    hovered = nil
                }
            }
            .onChange(of: palette.hoverDisarmToken) { hovered = nil }
    }

    /// Point → column, rejecting the gap between cells and empty slots in a partial row.
    private func column(at point: CGPoint) -> Int? {
        guard point.x >= 0 else { return nil }
        let pitch = cellWidth + spacing
        let column = Int(point.x / pitch)
        let positionInCell = point.x - CGFloat(column) * pitch
        guard column < cells, positionInCell <= cellWidth else { return nil }
        return column
    }
}
