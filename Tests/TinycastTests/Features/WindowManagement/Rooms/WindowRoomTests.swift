// Adapted from Rooms (MIT): https://github.com/saragordic/rooms/blob/main/LICENSE
import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Rooms")
    struct WindowRoomTests {
        typealias Cell = RoomGrid.Cell

        static let gap: CGFloat = 16
        static let area = CGRect(x: 0, y: 37, width: 1728, height: 1080)
        static let laptop = CGRect(x: 0, y: 33, width: 1728, height: 1000)
        static let monitor = CGRect(x: 0, y: 25, width: 2560, height: 1390)
        static let tidyKinds: [RoomLayoutKind] = [.focus, .columns, .grid]
        static let typicalMinimums = [
            CGSize.zero, CGSize(width: 360, height: 360), CGSize(width: 606, height: 454),
            CGSize(width: 600, height: 400)
        ]

        // MARK: Tiling

        @Test func oneWindowFillsTheCanvas() {
            #expect(
                RoomLayoutEngine.frames(count: 1, kind: .auto, in: Self.area, gap: Self.gap) == [
                    Self.canvas(Self.area)
                ])
        }

        @Test func focusGivesTheHeroTheFullHeightAndStacksTheRestInOneColumn() {
            let box = Self.canvas(Self.area)
            let focus = RoomLayoutEngine.frames(count: 3, kind: .focus, in: Self.area, gap: Self.gap)
            #expect(focus.count == 3)
            #expect(focus[0].minX == box.minX && focus[0].height == box.height)
            #expect(focus[0].width > focus[1].width, "the hero is the largest")
            #expect(focus[1].minX == focus[2].minX, "the side windows share one column")
            #expect(focus[2].minY - focus[1].maxY == Self.gap)
            #expect(focus[1].minX - focus[0].maxX == Self.gap)
            #expect(!Self.overlapping(focus) && Self.inside(focus, box))
        }

        @Test(arguments: tidyKinds, 1...8)
        func aTidyLayoutPlacesEveryWindowInsideTheCanvasWithoutOverlap(_ kind: RoomLayoutKind, _ count: Int) {
            let frames = RoomLayoutEngine.frames(count: count, kind: kind, in: Self.area, gap: Self.gap)
            #expect(frames.count == count)
            #expect(!Self.overlapping(frames))
            #expect(Self.inside(frames, Self.canvas(Self.area)))
        }

        @Test func aGridsShortLastRowStretches() {
            let grid = RoomLayoutEngine.frames(count: 3, kind: .grid, in: Self.area, gap: Self.gap)
            #expect(grid[2].width > grid[0].width && grid[2].minX == grid[0].minX)
        }

        @Test(arguments: RoomLayoutKind.allCases)
        func noLayoutFitsOrPlacesZeroWindows(_ kind: RoomLayoutKind) {
            #expect(!RoomLayoutEngine.fits(count: 0, kind: kind, in: Self.area, gap: Self.gap))
            #expect(RoomLayoutEngine.frames(count: 0, kind: kind, in: Self.area, gap: Self.gap).isEmpty)
        }

        @Test func distributionHandsOutWholePointsByWeightAndKeepsMinimums() {
            #expect(
                RoomLayoutEngine.distribute(1000, gap: 16, minimums: [0, 0, 0], weights: [1, 1, 1]).reduce(
                    0, +)
                    == 968)
            #expect(
                RoomLayoutEngine.distribute(1016, gap: 16, minimums: [0, 0], weights: [0.6, 0.4]) == [
                    600, 400
                ])
            #expect(
                RoomLayoutEngine.distribute(1000, gap: 16, minimums: [0, 600], weights: [0.6, 0.4]) == [
                    384, 600
                ])
        }

        // MARK: Minimum sizes

        @Test func focusWidensItsColumnForAWideAppAndTheHeroGivesWay() {
            let minimums = [CGSize.zero, .zero, CGSize(width: 900, height: 600)]
            let focus = RoomLayoutEngine.frames(
                count: 3, kind: .focus, in: Self.area, gap: Self.gap, minimums: minimums)
            #expect(focus[2].width >= 900 && focus[1].width >= 900)
            #expect(focus[0].maxX + Self.gap == focus[1].minX)
            #expect(!Self.overlapping(focus) && Self.inside(focus, Self.canvas(Self.area)))
        }

        @Test func aTallAppGetsItsHeightInTheColumn() {
            let minimums = [CGSize.zero, CGSize(width: 0, height: 684), .zero]
            let focus = RoomLayoutEngine.frames(
                count: 3, kind: .focus, in: Self.area, gap: Self.gap, minimums: minimums)
            #expect(focus[1].height >= 684)
            #expect(focus[2].minY - focus[1].maxY == Self.gap)
        }

        @Test func columnsShareWhatAWideAppLeaves() {
            let columns = RoomLayoutEngine.frames(
                count: 3, kind: .columns, in: Self.area, gap: Self.gap,
                minimums: [CGSize(width: 900, height: 0), .zero, .zero])
            #expect(columns[0].width >= 900)
            #expect(abs(columns[1].width - columns[2].width) <= 1)
        }

        @Test(arguments: tidyKinds)
        func zeroMinimumsChangeNothing(_ kind: RoomLayoutKind) {
            #expect(
                RoomLayoutEngine.frames(count: 5, kind: kind, in: Self.area, gap: Self.gap)
                    == RoomLayoutEngine.frames(
                        count: 5, kind: kind, in: Self.area, gap: Self.gap,
                        minimums: Array(repeating: .zero, count: 5)))
        }

        @Test func tallMinimumsFindATidyArrangementOnALaptop() {
            let heights = [
                CGSize.zero, CGSize(width: 0, height: 360), CGSize(width: 0, height: 454),
                CGSize(width: 0, height: 400)
            ]
            let focus = RoomLayoutEngine.frames(
                count: 4, kind: .focus, in: Self.laptop, gap: Self.gap, minimums: heights)
            #expect(Self.inside(focus, Self.canvas(Self.laptop)))
            #expect(!Self.overlapping(focus))
        }

        @Test(arguments: tidyKinds)
        func impossibleMinimumsMayOverlapButNeverLeaveTheScreen(_ kind: RoomLayoutKind) {
            let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
            let frames = RoomLayoutEngine.frames(
                count: 4, kind: kind, in: small, gap: Self.gap,
                minimums: Array(repeating: CGSize(width: 800, height: 500), count: 4))
            #expect(frames.allSatisfy { small.contains($0) })
        }

        @Test func knownWidthsAndHeightsBothFitAndTheMainWindowKeepsMostOfTheWidth() {
            let known = [
                CGSize.zero, CGSize(width: 360, height: 360), CGSize(width: 606, height: 454),
                CGSize(width: 0, height: 400)
            ]
            let focus = RoomLayoutEngine.frames(
                count: 4, kind: .focus, in: Self.laptop, gap: Self.gap, minimums: known)
            #expect(Self.inside(focus, Self.canvas(Self.laptop)) && !Self.overlapping(focus))
            #expect(focus[0].width >= (Self.canvas(Self.laptop).width - Self.gap) * 0.55)
        }

        @Test(arguments: tidyKinds)
        func anUnknownMinimumIsNeverSqueezedToNothing(_ kind: RoomLayoutKind) {
            let minimums = [CGSize(width: 360, height: 360), .zero, CGSize(width: 970, height: 600)]
            guard
                RoomLayoutEngine.fits(
                    count: 3, kind: kind, in: Self.laptop, gap: Self.gap, minimums: minimums)
            else {
                return
            }
            let frames = RoomLayoutEngine.frames(
                count: 3, kind: kind, in: Self.laptop, gap: Self.gap, minimums: minimums)
            #expect(frames[1].width >= RoomLayoutEngine.usable.width - 1)
            #expect(frames[1].height >= RoomLayoutEngine.usable.height - 1)
        }

        @Test(arguments: 2...8, tidyKinds)
        func everyWindowOfAFittingTidyLayoutIsUsable(_ count: Int, _ kind: RoomLayoutKind) {
            guard RoomLayoutEngine.fits(count: count, kind: kind, in: Self.laptop, gap: Self.gap) else {
                return
            }
            let frames = RoomLayoutEngine.frames(count: count, kind: kind, in: Self.laptop, gap: Self.gap)
            #expect(
                frames.allSatisfy {
                    $0.width >= RoomLayoutEngine.usable.width - 1
                        && $0.height >= RoomLayoutEngine.usable.height - 1
                })
        }

        // MARK: Auto and Stack

        @Test(arguments: [
            (3, area, RoomLayoutKind.focus), (4, area, .grid), (4, monitor, .focus), (6, monitor, .grid)
        ])
        func autoLaysOutLikeTheKindThatSuitsTheDisplay(
            _ count: Int, _ visible: CGRect, _ kind: RoomLayoutKind
        ) {
            #expect(
                RoomLayoutEngine.frames(count: count, kind: .auto, in: visible, gap: Self.gap)
                    == RoomLayoutEngine.frames(count: count, kind: kind, in: visible, gap: Self.gap))
        }

        static let big = CGSize(width: 900, height: 600)

        @Test(arguments: [
            (4, laptop, typicalMinimums, RoomLayoutKind.grid), (4, monitor, typicalMinimums, .focus),
            (2, laptop, [], .focus),
            (
                3, laptop,
                [
                    CGSize(width: 600, height: 400), CGSize(width: 480, height: 721),
                    CGSize(width: 360, height: 360)
                ], .columns
            ),
            (3, laptop, [big, big, big], .stack)
        ])
        func autoPicksTheKindForTheWindowsAndDisplay(
            _ count: Int, _ visible: CGRect, _ minimums: [CGSize], _ kind: RoomLayoutKind
        ) {
            #expect(
                RoomLayoutEngine.autoKind(count: count, in: visible, gap: Self.gap, minimums: minimums)
                    == kind)
        }

        @Test func twoWideAppsNeverFitSideBySide() {
            #expect(
                !RoomLayoutEngine.fits(
                    count: 2, kind: .columns, in: Self.laptop, gap: Self.gap, minimums: [Self.big, Self.big]))
        }

        @Test func aStackKeepsTheMainShareAndFansTheRestWithTitleBarsShowing() {
            let stack = RoomLayoutEngine.frames(
                count: 4, kind: .stack, in: Self.laptop, gap: Self.gap, minimums: Self.typicalMinimums)
            let box = Self.canvas(Self.laptop)
            let side = Array(stack.dropFirst())
            #expect(Self.inside(stack, box))
            #expect(stack[0].width >= (box.width - Self.gap) * 0.6 - 1, "the main window keeps its share")
            #expect(Set(side.map(\.size)).count == 1, "stacked windows share one size")
            #expect(
                side[0].minY > side[1].minY && side[1].minY > side[2].minY, "the second window sits lowest")
            #expect(side[0].minY - side[1].minY == RoomLayoutEngine.peek)
            #expect(side.allSatisfy { $0.height >= 454 }, "minimum heights still hold")
        }

        @Test(
            arguments: [
                CGRect(x: 0, y: 33, width: 1728, height: 1084), CGRect(x: 0, y: 25, width: 3360, height: 1385)
            ], 1...6)
        func aFittingLayoutIsCleanAndAutoOverlapsOnlyWhenItStacks(_ visible: CGRect, _ count: Int) {
            for minimums in Self.sampleMinimums(count: count) {
                for kind in Self.tidyKinds
                where RoomLayoutEngine.fits(
                    count: count, kind: kind, in: visible, gap: Self.gap, minimums: minimums)
                {
                    let frames = RoomLayoutEngine.frames(
                        count: count, kind: kind, in: visible, gap: Self.gap, minimums: minimums)
                    #expect(!Self.overlapping(frames), "\(kind) \(minimums)")
                    #expect(Self.inside(frames, Self.canvas(visible)), "\(kind) \(minimums)")
                }
                guard
                    RoomLayoutEngine.autoKind(count: count, in: visible, gap: Self.gap, minimums: minimums)
                        != .stack
                else { continue }
                let frames = RoomLayoutEngine.frames(
                    count: count, kind: .auto, in: visible, gap: Self.gap, minimums: minimums)
                #expect(!Self.overlapping(frames), "auto \(minimums)")
            }
        }

        // MARK: Gaps

        @Test func noGapReachesTheScreenEdgesWithWindowsTouching() {
            let zero = RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: 0)
            #expect(zero[0].minX == Self.area.minX && zero[1].maxX == Self.area.maxX)
            #expect(zero[1].minX == zero[0].maxX)
            #expect(zero[0].minY == Self.area.minY && zero[0].maxY == Self.area.maxY)
        }

        @Test func theEdgesTakeTheFullGapAndNeighboursSitOneGapApart() {
            let gapped = RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: 24)
            #expect(gapped[0].minX - Self.area.minX == 24 && Self.area.maxX - gapped[1].maxX == 24)
            #expect(gapped[1].minX - gapped[0].maxX == 24)
        }

        @Test func anAbsurdGapIsCappedAndANonFiniteOneReadsAsNone() {
            let absurd = RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: 10_000)
            #expect(absurd.allSatisfy { $0.width > 0 && Self.area.contains($0) })
            #expect(
                RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: .nan)
                    == RoomLayoutEngine.frames(count: 2, kind: .columns, in: Self.area, gap: 0))
        }

        // MARK: The grid

        static let handMadeCells = [
            Cell(column: 0, columns: 4, row: 0, rows: 6), Cell(column: 4, columns: 4, row: 0, rows: 6),
            Cell(column: 8, columns: 4, row: 0, rows: 6), Cell(column: 0, columns: 8, row: 6, rows: 6),
            Cell(column: 8, columns: 4, row: 6, rows: 6)
        ]

        @Test func aHandMadeRoomIsReadAsCustomAndSnapsToItsCells() {
            let reading = RoomArrangement.read(Self.roomByHand(Self.monitor), in: Self.monitor, gap: Self.gap)
            #expect(reading.kind == .custom, "⅔ + ⅓ under three thirds is not mistaken for a grid")
            #expect(reading.cells == Self.handMadeCells)
        }

        @Test func aCustomLayoutDrawsWithExactGapsAndSpans() throws {
            let frames = try #require(RoomGrid.frames(Self.handMadeCells, in: Self.monitor, gap: Self.gap))
            #expect(
                frames[1].minX - frames[0].maxX == Self.gap && frames[2].minX - frames[1].maxX == Self.gap)
            #expect(frames[4].minX - frames[3].maxX == Self.gap, "⅔ and ⅓ keep one gap")
            #expect(frames[3].minY - frames[0].maxY == Self.gap, "rows keep one gap")
            #expect(
                frames[3].minX == frames[0].minX && frames[3].maxX == frames[1].maxX, "⅔ spans two thirds")
            #expect(frames[4].maxX == frames[2].maxX)
        }

        @Test func aCustomLayoutFitsAnotherDisplay() throws {
            let moved = try #require(RoomGrid.frames(Self.handMadeCells, in: Self.laptop, gap: Self.gap))
            #expect(moved.count == 5 && moved.allSatisfy { Self.laptop.contains($0) })
        }

        static let region = CGRect(x: 0, y: 0, width: 2366, height: 1331)

        @Test func gridColumnsWidenForAppsAndKeepOneGap() throws {
            let thirds = [
                Cell(column: 0, columns: 4, row: 0, rows: 12), Cell(column: 4, columns: 4, row: 0, rows: 12),
                Cell(column: 8, columns: 4, row: 0, rows: 12)
            ]
            let minimums = [
                CGSize(width: 400, height: 300), CGSize(width: 900, height: 600),
                CGSize(width: 600, height: 400)
            ]
            let widened = try #require(
                RoomGrid.frames(thirds, in: Self.region, gap: Self.gap, minimums: minimums))
            #expect(widened[1].width >= 900 && widened[2].width >= 600 && widened[0].width >= 400)
            #expect(
                widened[1].minX - widened[0].maxX == Self.gap && widened[2].minX - widened[1].maxX == Self.gap
            )
        }

        @Test func zeroMinimumsChangeNoGridFrame() {
            let two = [
                Cell(column: 0, columns: 8, row: 0, rows: 6), Cell(column: 8, columns: 4, row: 0, rows: 6)
            ]
            #expect(
                RoomGrid.frames(two, in: Self.region, gap: Self.gap)
                    == RoomGrid.frames(two, in: Self.region, gap: Self.gap, minimums: [.zero, .zero]))
        }

        @Test func anEmptyRowBetweenWindowsFillsAndAFullWindowStaysPut() {
            let holey = [
                Cell(column: 7, columns: 5, row: 0, rows: 12), Cell(column: 0, columns: 7, row: 6, rows: 6),
                Cell(column: 0, columns: 7, row: 0, rows: 5)
            ]
            let filled = RoomGrid.fillingHoles(holey)
            #expect(filled.map { $0.columns * $0.rows }.reduce(0, +) == 144)
            #expect(filled[0] == holey[0])
        }

        @Test func windowsShortOfTheEdgesFillTheScreen() {
            let loose = RoomGrid.fillingHoles([
                Cell(column: 1, columns: 4, row: 1, rows: 10), Cell(column: 6, columns: 5, row: 0, rows: 11)
            ])
            #expect(loose.map { $0.columns * $0.rows }.reduce(0, +) == 144)
        }

        @Test func growingNeverCrossesADiagonalNeighbour() {
            let diagonal = RoomGrid.fillingHoles([
                Cell(column: 1, columns: 1, row: 1, rows: 1), Cell(column: 0, columns: 1, row: 0, rows: 1)
            ])
            let rects = diagonal.map { CGRect(x: $0.column, y: $0.row, width: $0.columns, height: $0.rows) }
            #expect(!rects[0].intersects(rects[1]))
        }

        @Test(arguments: [
            Cell(column: -1, columns: 4, row: 0, rows: 12), Cell(column: 0, columns: 0, row: 0, rows: 0),
            Cell(column: Int.max, columns: Int.max, row: 0, rows: 1)
        ])
        func aMalformedCellIsLeftAloneAndDrawsNothing(_ cell: Cell) {
            #expect(RoomGrid.fillingHoles([cell]) == [cell])
            #expect(RoomGrid.frames([cell], in: Self.area, gap: Self.gap) == nil)
        }

        @Test(arguments: [
            ([CGRect.infinite], area), ([CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)], area),
            ([area], CGRect.infinite), ([CGRect(x: 1e30, y: 0, width: 100, height: 100)], area)
        ])
        func anUnplaceableFrameOrDisplayHasNoCells(_ frames: [CGRect], _ display: CGRect) {
            #expect(RoomGrid.cells(for: frames, in: display, gap: Self.gap) == nil)
        }

        // MARK: Reading an arrangement

        @Test func roughColumnsReadAsColumnsInOrder() {
            let exact = RoomLayoutEngine.frames(count: 3, kind: .columns, in: Self.monitor, gap: Self.gap)
            let rough = exact.map { $0.offsetBy(dx: 12, dy: -9).insetBy(dx: 6, dy: 4) }
            let reading = RoomArrangement.read(rough, in: Self.monitor, gap: Self.gap)
            #expect(reading.kind == .columns)
            #expect(reading.order == [0, 1, 2])
        }

        @Test func whoeverHoldsTheBigSpotBecomesMain() {
            let focus = RoomLayoutEngine.frames(count: 3, kind: .focus, in: Self.monitor, gap: Self.gap)
            let reading = RoomArrangement.read(
                [focus[1], focus[2], focus[0]], in: Self.monitor, gap: Self.gap)
            #expect(reading.kind == .focus && reading.order.first == 2)
            #expect(Set(reading.order) == [0, 1, 2], "every window keeps a place")
        }

        @Test func sideBySideWindowsSnapToTheGrid() {
            let reading = RoomArrangement.read(Self.looseCustom, in: Self.monitor, gap: Self.gap)
            #expect(reading.kind == .custom)
            #expect(reading.order == [0, 1, 2])
            #expect(reading.cells?.count == 3)
        }

        @Test func aStackReadsAsAStack() {
            let stack = RoomLayoutEngine.frames(count: 4, kind: .stack, in: Self.monitor, gap: Self.gap)
            #expect(RoomArrangement.read(stack, in: Self.monitor, gap: Self.gap).kind == .stack)
        }

        @Test func overlappingOnPurposeIsKeptExactly() {
            let cascade = (0..<3).map { CGRect(x: 100 + 40 * $0, y: 100 + 40 * $0, width: 900, height: 700) }
            #expect(RoomArrangement.read(cascade, in: Self.monitor, gap: Self.gap).kind == .saved)
        }

        @Test func oneWindowReadsAsFocus() {
            #expect(RoomArrangement.read([Self.area], in: Self.area, gap: Self.gap).kind == .focus)
        }

        // MARK: Building inputs and reading results

        static let looseCustom = [
            CGRect(x: 100, y: 200, width: 700, height: 500),
            CGRect(x: 900, y: 120, width: 1100, height: 1200),
            CGRect(x: 300, y: 800, width: 500, height: 400)
        ]

        static func canvas(_ visible: CGRect, gap: CGFloat = gap) -> CGRect {
            RoomLayoutEngine.Area(visible: visible, gap: gap).canvas
        }

        static func overlapping(_ frames: [CGRect]) -> Bool {
            frames.indices.contains { i in
                frames.indices.contains { j in
                    guard i < j else { return false }
                    let shared = frames[i].intersection(frames[j])
                    return !shared.isNull && shared.width > 0 && shared.height > 0
                }
            }
        }

        static func inside(_ frames: [CGRect], _ box: CGRect) -> Bool {
            frames.allSatisfy { box.insetBy(dx: -1, dy: -1).contains($0) }
        }

        static func roomByHand(_ visible: CGRect) -> [CGRect] {
            let x = visible.minX, y = visible.minY, w = visible.width, h = visible.height
            return [
                CGRect(x: x + 10, y: y + 12, width: w / 3 - 22, height: h / 2 - 20),
                CGRect(x: x + w / 3 + 4, y: y + 8, width: w / 3 - 14, height: h / 2 - 14),
                CGRect(x: x + 2 * w / 3 + 6, y: y + 14, width: w / 3 - 20, height: h / 2 - 22),
                CGRect(x: x + 12, y: y + h / 2 + 6, width: 2 * w / 3 - 24, height: h / 2 - 18),
                CGRect(x: x + 2 * w / 3 + 8, y: y + h / 2 + 10, width: w / 3 - 20, height: h / 2 - 22)
            ]
        }

        static func sampleMinimums(count: Int) -> [[CGSize]] {
            let sizes = [
                CGSize(width: 900, height: 600), CGSize(width: 606, height: 454),
                CGSize(width: 600, height: 400),
                CGSize(width: 360, height: 360), .zero
            ]
            return (0..<60).map { seed in
                var value = UInt64(seed * 7919 + count)
                return (0..<count).map { _ in
                    value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return sizes[Int((value >> 33) % UInt64(sizes.count))]
                }
            }
        }
    }
}
