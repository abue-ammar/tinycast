import Testing

@testable import Tinycast

extension EmojiSuite.EmojiTests {
    struct Grid: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let counts: [Int]
        var columns = 8

        var geometry: PaletteGridGeometry { PaletteGridGeometry(counts: counts, columns: columns) }
        var indices: Range<Int> { 0..<counts.reduce(0, +) }
        var lastRow: Int { counts.reduce(0) { $0 + rows(in: $1) } - 1 }

        func cell(_ flat: Int) -> (row: Int, column: Int) {
            var row = 0
            var start = 0
            for count in counts {
                if flat < start + count { return (row + (flat - start) / columns, (flat - start) % columns) }
                row += rows(in: count)
                start += count
            }
            return (row, 0)
        }

        func length(ofRow row: Int) -> Int {
            var first = 0
            for count in counts {
                if row < first + rows(in: count) { return min(count - (row - first) * columns, columns) }
                first += rows(in: count)
            }
            return 0
        }

        private func rows(in count: Int) -> Int { (count + columns - 1) / columns }
    }

    /// `EmojiGrid.sections` skips an empty category, so no shape here carries an empty section.
    static let grids =
        [
            Grid(testDescription: "the emoji grid", counts: [8, 20, 5]),
            Grid(testDescription: "emoji search results", counts: [33]),
            Grid(testDescription: "a single emoji result", counts: [1])
        ]
        + (1...9).flatMap { a in
            (1...9).flatMap { b in
                (1...9).map { c in Grid(testDescription: "[\(a), \(b), \(c)]", counts: [a, b, c]) }
            }
        }

    @Test func verticalMovesCrossSectionsByColumn() {
        let grid = PaletteGridGeometry(counts: [8, 20, 5], columns: 8)
        #expect(grid.down(from: 3) == 8 + 3, "from a section's last row into the same column of the next")
        #expect(grid.up(from: 8 + 3) == 3, "from a section's first row into the same column of the previous")
        #expect(grid.down(from: 8 + 16 + 3) == 28 + 3, "the third section is entered by column")
        #expect(grid.up(from: 28 + 3) == 8 + 16 + 3, "and left again by the same column")
    }

    @Test(arguments: grids)
    func aVerticalMoveStaysOnARow(_ grid: Grid) {
        let geometry = grid.geometry
        let indices = grid.indices
        for flat in indices {
            #expect(indices.contains(geometry.down(from: flat)), "down from \(flat)")
            #expect(indices.contains(geometry.up(from: flat)), "up from \(flat)")
        }
    }

    @Test(arguments: grids)
    func aVerticalMoveNeverReversesTheFlatOrder(_ grid: Grid) {
        let geometry = grid.geometry
        for flat in grid.indices {
            #expect(geometry.down(from: flat) >= flat, "down from \(flat)")
            #expect(geometry.up(from: flat) <= flat, "up from \(flat)")
        }
    }

    /// The column is kept, except onto a shorter row, which clamps to its last cell.
    @Test(arguments: grids)
    func aVerticalMoveKeepsItsColumn(_ grid: Grid) {
        let geometry = grid.geometry
        for flat in grid.indices {
            let here = grid.cell(flat)
            let down = geometry.down(from: flat)
            let up = geometry.up(from: flat)
            let lastBelow = grid.length(ofRow: here.row + 1) - 1
            let lastAbove = grid.length(ofRow: here.row - 1) - 1
            #expect(
                down == flat || grid.cell(down).column == min(here.column, lastBelow), "down from \(flat)")
            #expect(up == flat || grid.cell(up).column == min(here.column, lastAbove), "up from \(flat)")
        }
    }

    @Test(arguments: grids)
    func aVerticalMoveStepsExactlyOneVisualRowOrStopsAtTheEnd(_ grid: Grid) {
        let geometry = grid.geometry
        for flat in grid.indices {
            let here = grid.cell(flat)
            let down = geometry.down(from: flat)
            let up = geometry.up(from: flat)
            #expect(
                down == flat ? here.row == grid.lastRow : grid.cell(down).row == here.row + 1,
                "down from \(flat)")
            #expect(up == flat ? here.row == 0 : grid.cell(up).row == here.row - 1, "up from \(flat)")
        }
    }

    @Test(arguments: [0, 1])
    func horizontalArrowsStayWithTheCaretWhenThereIsNoOtherCell(_ count: Int) {
        #expect(EmojiGridGeometry.horizontalMove(from: 0, by: 1, count: count) == nil)
        #expect(EmojiGridGeometry.horizontalMove(from: 0, by: -1, count: count) == nil)
    }

    @Test(arguments: grids.filter { $0.indices.count > 1 })
    func aHorizontalMoveStepsOneCell(_ grid: Grid) {
        let count = grid.indices.count
        for flat in grid.indices {
            let right = EmojiGridGeometry.horizontalMove(from: flat, by: 1, count: count)
            let left = EmojiGridGeometry.horizontalMove(from: flat, by: -1, count: count)
            #expect(right == min(flat + 1, count - 1), "→ from \(flat)")
            #expect(left == max(flat - 1, 0), "← from \(flat)")
        }
    }
}
