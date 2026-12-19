import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Layouts")
    struct WindowLayoutTests {
        typealias Screen = WindowPlacementEngine.Screen

        /// The reference display: at the AX origin, evenly divisible by halves and thirds.
        static let mainScreen = Screen(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        static let rightScreen = Screen(
            id: 2, frame: CGRect(x: 1440, y: -300, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1440, y: -275, width: 2560, height: 1415))
        /// A display entirely in negative coordinates: the case a stray absolute coordinate breaks.
        static let leftScreen = Screen(
            id: 3, frame: CGRect(x: -1920, y: -100, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: -75, width: 1920, height: 1055))
        static let screens = [mainScreen, rightScreen, leftScreen]
        static let size = CGSize(width: 400, height: 300)

        // MARK: The record

        @Test func anEntryIDIsNamespacedAndRoundTrips() {
            let layout = Self.layout(entries: [Self.entry()])
            #expect(layout.entryID.hasPrefix("window-layout:"))
            #expect(WindowLayout.id(fromEntryID: layout.entryID) == layout.id)
            #expect(WindowLayout.id(fromEntryID: "quicklink:\(layout.id)") == nil, "another feature's id")
            #expect(WindowLayout.id(fromEntryID: "window-layout:not-a-uuid") == nil)
        }

        @Test func aChosenGlyphWinsOverTheSharedOne() {
            var layout = Self.layout(entries: [Self.entry()])
            #expect(layout.symbol == WindowLayout.sfSymbol)
            layout.iconSymbol = "star"
            #expect(layout.symbol == "star")
        }

        @Test(arguments: [([1, 1], "2 windows"), ([1, 2], "2 windows · 2 displays")])
        func theSummaryCountsWindowsAndNamesMoreThanOneDisplay(_ displays: [Int], _ expected: String) {
            let layout = Self.layout(entries: displays.map { Self.entry(display: $0) })
            #expect(layout.summary == expected)
        }

        @Test func layoutsOrderCaseInsensitivelyByName() {
            let alpha = WindowLayout(name: "alpha", entries: [Self.entry()])
            let beta = WindowLayout(name: "Beta", entries: [Self.entry()])
            #expect(WindowLayout.precedes(alpha, beta))
            #expect(!WindowLayout.precedes(beta, alpha))
        }

        // MARK: The anchor grid

        @Test func theGridHasNineDistinctlySpelledAndLabelledPositions() {
            #expect(WindowLayoutAnchor.allCases.count == 9)
            #expect(Set(WindowLayoutAnchor.allCases.map(\.rawValue)).count == 9)
            #expect(Set(WindowLayoutAnchor.allCases.map(\.title)).count == 9)
        }

        /// The AX-orientation lock: `.min` is the top, since +Y points down here.
        @Test func anchorsPlaceInAXSpace() {
            let box = Self.mainScreen.visibleFrame
            #expect(WindowLayoutAnchor.topLeft.placement.place(Self.size, in: box).minY == box.minY)
            #expect(WindowLayoutAnchor.topLeft.placement.place(Self.size, in: box).minX == box.minX)
            #expect(WindowLayoutAnchor.bottomRight.placement.place(Self.size, in: box).maxY == box.maxY)
            #expect(WindowLayoutAnchor.center.placement.place(Self.size, in: box).midX == box.midX)
        }

        @Test(arguments: WindowLayoutAnchor.allCases)
        func anAnchorRoundTripsThroughItsAxisPair(_ anchor: WindowLayoutAnchor) {
            let placement = anchor.placement
            #expect(
                WindowLayoutAnchor.named(horizontal: placement.horizontal, vertical: placement.vertical)
                    == anchor
            )
        }

        // MARK: Resolving

        @Test(arguments: [
            (0.5, 1.0, WindowLayoutAnchor.topLeft, CGRect(x: 0, y: 0, width: 720, height: 900)),
            (0.5, 1, .topRight, CGRect(x: 720, y: 0, width: 720, height: 900)),
            (1, 1, .center, mainScreen.visibleFrame),
            (0.5, 0.5, .center, CGRect(x: 360, y: 225, width: 720, height: 450)),
            (0.5, 0.5, .bottomRight, CGRect(x: 720, y: 450, width: 720, height: 450))
        ])
        func anEntryResolvesToItsExactFrame(
            _ width: CGFloat, _ height: CGFloat, _ anchor: WindowLayoutAnchor, _ expected: CGRect
        ) {
            let entry = Self.entry(width: width, height: height, anchor: anchor)
            #expect(WindowLayoutGeometry.resolve(entry, on: Self.mainScreen, gap: 0) == expected)
        }

        @Test(arguments: screens.indices, WindowLayoutAnchor.allCases)
        func aFractionResolvesTheSameWhereverTheDisplaySits(_ index: Int, _ anchor: WindowLayoutAnchor) throws
        {
            let screen = Self.screens[index]
            let frame = try #require(
                WindowLayoutGeometry.resolve(
                    Self.entry(width: 0.5, height: 0.5, anchor: anchor), on: screen, gap: 0))
            #expect(screen.visibleFrame.contains(frame))
            #expect(frame.width == (screen.visibleFrame.width * 0.5).rounded())
        }

        @Test(arguments: [
            (
                WindowLayoutAnchor.topLeft, CGPoint(x: 40, y: 40),
                CGRect(x: 40, y: 40, width: 720, height: 450)
            ),
            (.bottomRight, CGPoint(x: 999, y: 999), CGRect(x: 720, y: 450, width: 720, height: 450)),
            (.bottomRight, CGPoint(x: -20, y: -20), CGRect(x: 700, y: 430, width: 720, height: 450))
        ])
        func anOffsetMovesTheFrameAndAnEdgeClampsItWithoutResizing(
            _ anchor: WindowLayoutAnchor, _ offset: CGPoint, _ expected: CGRect
        ) {
            let entry = Self.entry(width: 0.5, height: 0.5, anchor: anchor, offset: offset)
            #expect(WindowLayoutGeometry.resolve(entry, on: Self.mainScreen, gap: 0) == expected)
        }

        @Test(arguments: [0, -1, 2, .nan, .infinity] as [CGFloat])
        func aDegenerateFractionStillResolvesToAUsableFrameOnScreen(_ fraction: CGFloat) throws {
            let frame = try #require(
                WindowLayoutGeometry.resolve(
                    Self.entry(width: fraction, height: fraction), on: Self.mainScreen, gap: 0))
            #expect(frame.width >= 1 && frame.height >= 1)
            #expect(frame.width.isFinite && frame.height.isFinite)
            #expect(Self.mainScreen.visibleFrame.contains(frame))
        }

        @Test(arguments: [.nan, .infinity] as [CGFloat])
        func aNonFiniteOffsetResolvesAsNoOffset(_ offset: CGFloat) {
            let entry = Self.entry(width: 0.5, height: 0.5, offset: CGPoint(x: offset, y: offset))
            #expect(
                WindowLayoutGeometry.resolve(entry, on: Self.mainScreen, gap: 0)
                    == CGRect(x: 360, y: 225, width: 720, height: 450))
        }

        @Test func aDisplayWithNoVisibleFrameResolvesToNothing() {
            let empty = Screen(id: 9, frame: .zero, visibleFrame: .zero)
            #expect(WindowLayoutGeometry.resolve(Self.entry(), on: empty, gap: 0) == nil)
        }

        @Test func aGapInsetsTheBoxOnEverySide() {
            #expect(
                WindowLayoutGeometry.resolve(Self.entry(), on: Self.mainScreen, gap: 8)
                    == CGRect(x: 8, y: 8, width: 1424, height: 884))
        }

        @Test(arguments: [0, -1, .nan] as [CGFloat])
        func noUsableGapLeavesTheVisibleFrameAlone(_ gap: CGFloat) {
            #expect(WindowLayoutGeometry.box(Self.mainScreen, gap: gap) == Self.mainScreen.visibleFrame)
        }

        /// Capped at a tenth of the shorter side, so a huge gap can't produce a zero-size box.
        @Test func anAbsurdGapStillLeavesAUsableBox() {
            let huge = WindowLayoutGeometry.box(Self.mainScreen, gap: 100_000)
            #expect(huge.width > 0 && huge.height > 0)
        }

        // MARK: Capturing

        @Test(arguments: WindowLayoutAnchor.allCases)
        func aFrameExactlyAtAnAnchorDescribesAsItWithNoOffset(_ anchor: WindowLayoutAnchor) {
            let box = Self.mainScreen.visibleFrame
            let capture = WindowLayoutGeometry.describe(
                anchor.placement.place(Self.size, in: box), on: Self.mainScreen, gap: 0)
            #expect(capture.anchor == anchor)
            #expect(capture.offset == .zero)
            #expect(capture.widthFraction == Self.size.width / box.width, "the exact ratio")
        }

        @Test func theRoundTripCoversAMeaningfulNumberOfFrames() {
            let count = Self.screens.indices.reduce(0) { total, index in
                total
                    + [0, 8, 64].reduce(0) {
                        $0 + Self.roundTripFrames(on: Self.screens[index], gap: $1).count
                    }
            }
            #expect(count > 200)
        }

        /// Whole points only: `resolve` rounds its four edges, so a half-point frame is pinned below.
        @Test(arguments: screens.indices, [0, 8, 64] as [CGFloat])
        func resolvingADescribedWholePointFrameGivesItBack(_ index: Int, _ gap: CGFloat) {
            let screen = Self.screens[index]
            for frame in Self.roundTripFrames(on: screen, gap: gap) {
                #expect(Self.resolveDescribed(frame, on: screen, gap: gap) == frame)
            }
        }

        @Test func aFractionalFrameRoundTripsToItsRoundedSelf() {
            let fractional = CGRect(x: 100.5, y: 200.5, width: 400, height: 300)
            #expect(
                Self.resolveDescribed(fractional, on: Self.mainScreen, gap: 0)
                    == WindowPlacementEngine.rounded(fractional))
        }

        @Test func onePointOffAnEdgeStaysThatEdgeWithTheResidualAsOffset() {
            let box = Self.mainScreen.visibleFrame
            let nudged = CGRect(origin: CGPoint(x: box.minX + 1, y: box.minY), size: Self.size)
            let capture = WindowLayoutGeometry.describe(nudged, on: Self.mainScreen, gap: 0)
            #expect(capture.anchor == .topLeft, "not the centre")
            #expect(capture.offset == CGPoint(x: 1, y: 0))
        }

        @Test func aWindowAgainstTheTrailingEdgeDescribesAsTrailing() {
            let box = Self.mainScreen.visibleFrame
            let right = CGRect(
                origin: CGPoint(x: box.maxX - Self.size.width, y: box.midY - Self.size.height / 2),
                size: Self.size)
            #expect(WindowLayoutGeometry.describe(right, on: Self.mainScreen, gap: 0).anchor == .right)
        }

        @Test(arguments: Array(stride(from: CGFloat(0), through: 600, by: 50)))
        func eachAxisPicksItsAnchorFromItsOwnAxisAlone(_ dy: CGFloat) {
            let box = Self.mainScreen.visibleFrame
            let frame = CGRect(origin: CGPoint(x: box.minX, y: box.minY + dy), size: Self.size)
            #expect(
                WindowLayoutGeometry.describe(frame, on: Self.mainScreen, gap: 0).anchor.placement.horizontal
                    == .min)
        }

        // MARK: Fuzz

        static let fuzzGaps: [CGFloat] = [0, 2, 64, -1, .nan, 1e6]
        static let fuzzFractions: [CGFloat] = [0, 0.05, 0.5, 1, 2, -1, .nan, .infinity]
        static let fuzzOffsets: [CGFloat] = [0, 40, -40, 1e9, .nan]

        @Test func theFuzzSweepExercisesAMeaningfulNumberOfEntries() {
            let resolved = Self.screens.flatMap { screen in
                Self.fuzzGaps.flatMap { gap in
                    WindowLayoutAnchor.allCases.flatMap { anchor in
                        Self.fuzzFractions.flatMap { fraction in
                            Self.fuzzOffsets.compactMap { offset in
                                WindowLayoutGeometry.resolve(
                                    Self.entry(
                                        display: screen.id, width: fraction, height: fraction, anchor: anchor,
                                        offset: CGPoint(x: offset, y: offset)), on: screen, gap: gap)
                            }
                        }
                    }
                }
            }
            #expect(resolved.count > 1000)
        }

        @Test(arguments: screens.indices, fuzzGaps)
        func everyEntryResolvesSoundlyAndSurvivesADescribeRoundTrip(_ index: Int, _ gap: CGFloat) throws {
            let screen = Self.screens[index]
            let box = WindowLayoutGeometry.box(screen, gap: gap)
            for anchor in WindowLayoutAnchor.allCases {
                for fraction in Self.fuzzFractions {
                    for offset in Self.fuzzOffsets {
                        let label = "\(anchor.rawValue) \(fraction) \(offset)"
                        let item = Self.entry(
                            display: screen.id, width: fraction, height: fraction, anchor: anchor,
                            offset: CGPoint(x: offset, y: offset))
                        let frame = try #require(
                            WindowLayoutGeometry.resolve(item, on: screen, gap: gap), "\(label)")
                        #expect(
                            frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite
                                && frame.height.isFinite,
                            "non-finite: \(label)")
                        #expect(frame.width >= 1 && frame.height >= 1, "collapsed: \(label)")
                        #expect(box.insetBy(dx: -0.5, dy: -0.5).contains(frame), "outside the box: \(label)")
                        #expect(WindowLayoutGeometry.resolve(item, on: screen, gap: gap) == frame, "\(label)")
                        let capture = WindowLayoutGeometry.describe(frame, on: screen, gap: gap)
                        var again = item
                        again.widthFraction = capture.widthFraction
                        again.heightFraction = capture.heightFraction
                        again.anchor = capture.anchor
                        again.offset = capture.offset
                        #expect(
                            WindowLayoutGeometry.resolve(again, on: screen, gap: gap) == frame,
                            "drifts: \(label)"
                        )
                        #expect((0...1).contains(capture.widthFraction), "capture out of range: \(label)")
                        #expect(capture.offset.x.isFinite, "capture out of range: \(label)")
                    }
                }
            }
        }

        // MARK: Building inputs and reading results

        static func display(_ index: Int) -> WindowLayoutDisplay {
            WindowLayoutDisplay(uuid: "UUID-\(index)", name: "Display \(index)")
        }

        static func target(_ screen: Screen, _ index: Int) -> WindowLayoutScreen {
            WindowLayoutScreen(display: display(index), screen: screen)
        }

        static func entry(
            bundleID: String = "com.example.app", display index: Int = 1, width: CGFloat = 1,
            height: CGFloat = 1,
            anchor: WindowLayoutAnchor = .center, offset: CGPoint = .zero, argument: String? = nil
        ) -> WindowLayoutEntry {
            WindowLayoutEntry(
                bundleID: bundleID, argument: argument, display: display(index), widthFraction: width,
                heightFraction: height, anchor: anchor, offset: offset)
        }

        static func layout(
            _ name: String = "Office", entries: [WindowLayoutEntry], gap: Bool = false
        ) -> WindowLayout {
            WindowLayout(name: name, usesPreferredGap: gap, entries: entries)
        }

        static func roundTripFrames(on screen: Screen, gap: CGFloat) -> [CGRect] {
            let box = WindowLayoutGeometry.box(screen, gap: gap)
            let swept = CGSize(width: 517, height: 331)
            let fractions = stride(from: CGFloat(0), through: 1, by: 0.25)
            let frames =
                [box, CGRect(origin: box.origin, size: CGSize(width: 1, height: 1))]
                + WindowLayoutAnchor.allCases.map { $0.placement.place(size, in: box) }
                + fractions.flatMap { dx in
                    fractions.map { dy in
                        CGRect(
                            x: (box.minX + (box.width - swept.width) * dx).rounded(),
                            y: (box.minY + (box.height - swept.height) * dy).rounded(), width: swept.width,
                            height: swept.height)
                    }
                }
            return frames.map(WindowPlacementEngine.rounded).filter { box.contains($0) }
        }

        static func resolveDescribed(_ frame: CGRect, on screen: Screen, gap: CGFloat) -> CGRect? {
            let capture = WindowLayoutGeometry.describe(frame, on: screen, gap: gap)
            let item = entry(
                display: screen.id, width: capture.widthFraction, height: capture.heightFraction,
                anchor: capture.anchor, offset: capture.offset)
            return WindowLayoutGeometry.resolve(item, on: screen, gap: gap)
        }
    }
}
