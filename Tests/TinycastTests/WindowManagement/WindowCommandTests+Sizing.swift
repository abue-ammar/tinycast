import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowCommandTests {
    // MARK: Gaps

    /// The outer edge takes the full gap; an interior edge half of it.
    @Test(arguments: [
        (WindowCommand.ID.leftHalf, 10.0, CGRect(x: 10, y: 10, width: 705, height: 880)),
        (.rightHalf, 10, CGRect(x: 725, y: 10, width: 705, height: 880)),
        (.firstThreeFourths, 10, CGRect(x: 10, y: 10, width: 1065, height: 880)),
        (.lastThreeFourths, 10, CGRect(x: 365, y: 10, width: 1065, height: 880)),
        (.maximize, 12, CGRect(x: 12, y: 12, width: 1416, height: 876))
    ])
    func aGappedTileLandsOnItsExactFrame(_ command: WindowCommand.ID, _ gap: CGFloat, _ expected: CGRect) {
        #expect(Self.frame(command, gap: gap) == expected)
    }

    /// An odd gap must not drift when halved and rounded.
    @Test(arguments: [
        (WindowCommand.ID.leftHalf, WindowCommand.ID.rightHalf, 10.0), (.firstThird, .centerThird, 10),
        (.centerThird, .lastThird, 10), (.leftHalf, .rightHalf, 9)
    ])
    func theGutterBetweenNeighboursIsExactlyTheGap(
        _ leading: WindowCommand.ID, _ trailing: WindowCommand.ID, _ gap: CGFloat
    ) throws {
        let left = try #require(Self.frame(leading, gap: gap))
        let right = try #require(Self.frame(trailing, gap: gap))
        #expect(left.maxX + gap == right.minX)
    }

    @Test func theGutterBetweenVerticalHalvesIsExactlyTheGap() throws {
        let top = try #require(Self.frame(.topHalf, gap: 10))
        let bottom = try #require(Self.frame(.bottomHalf, gap: 10))
        #expect(top.maxY + 10 == bottom.minY)
    }

    @Test func quartersKeepOneGapBetweenThemAndStayInsetFromEveryEdge() throws {
        let quarters = try [
            WindowCommand.ID.topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter
        ]
        .map { try #require(Self.frame($0, gap: 10)) }
        #expect(quarters[0].maxX + 10 == quarters[1].minX)
        #expect(quarters[0].maxY + 10 == quarters[2].minY)
        #expect(quarters.allSatisfy { $0.minX >= 10 && $0.minY >= 10 && $0.maxX <= 1430 && $0.maxY <= 890 })
    }

    /// Degenerate gaps must never produce an unusable window.
    @Test(arguments: [-5, 0, 10_000] as [CGFloat])
    func anyGapStillYieldsAPositiveTileOnScreen(_ gap: CGFloat) throws {
        let tile = try #require(Self.frame(.leftHalf, gap: gap))
        #expect(tile.width > 0 && tile.height > 0)
        #expect(Self.mainScreen.visibleFrame.contains(tile))
    }

    @Test(arguments: [-5, .nan, .infinity] as [CGFloat])
    func aNegativeOrNonFiniteGapReadsAsZero(_ gap: CGFloat) throws {
        let expected = try #require(Self.frame(.leftHalf))
        #expect(Self.frame(.leftHalf, gap: gap) == expected)
    }

    @Test func anOversizedFiniteGapIsCappedToATenthOfTheSmallerSide() throws {
        let expected = try #require(Self.frame(.leftHalf, gap: 90))
        #expect(Self.frame(.leftHalf, gap: 10_000) == expected)
    }

    // MARK: Sizing

    @Test func maximizeFillsTheVisibleFrame() {
        #expect(Self.frame(.maximize) == Self.mainScreen.visibleFrame)
    }

    @Test func almostMaximizeIsCentredAndIdempotent() throws {
        let almost = try #require(Self.frame(.almostMaximize))
        #expect(almost == CGRect(x: 72, y: 45, width: 1296, height: 810))
        #expect(Self.frame(.almostMaximize, window: almost) == almost)
        #expect(almost.midX == Self.mainScreen.visibleFrame.midX)
        #expect(almost.midY == Self.mainScreen.visibleFrame.midY)
    }

    @Test func reasonableSizeIsSixtyPercentAndIdempotent() throws {
        let reasonable = try #require(Self.frame(.reasonableSize))
        #expect(reasonable == CGRect(x: 288, y: 180, width: 864, height: 540))
        #expect(Self.frame(.reasonableSize, window: reasonable) == reasonable)
    }

    /// Small displays never reach the cap, so the fraction is what shows.
    @Test func reasonableSizeIsUncappedOnASmallDisplay() {
        let small = Self.screen(7, CGRect(x: 0, y: 0, width: 1280, height: 800))
        #expect(Self.frame(.reasonableSize, on: small) == CGRect(x: 256, y: 160, width: 768, height: 480))
    }

    /// Large ones do, which is what keeps the command display-independent.
    @Test func reasonableSizeCapsCentredOnALargeDisplay() throws {
        let large = Self.screen(8, CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let capped = try #require(Self.frame(.reasonableSize, on: large))
        #expect(capped.width == 1025 && capped.height == 900)
        #expect(large.visibleFrame.contains(capped))
        #expect(abs(capped.midX - large.visibleFrame.midX) <= 0.5)
        #expect(abs(capped.midY - large.visibleFrame.midY) <= 0.5)
    }

    @Test func maximizeHeightAndWidthKeepTheOtherAxisExactly() throws {
        let window = CGRect(x: 100, y: 200, width: 300, height: 400)
        let tall = try #require(Self.frame(.maximizeHeight, window: window))
        #expect(tall.minX == 100 && tall.width == 300)
        #expect(tall.minY == 0 && tall.height == 900)
        let wide = try #require(Self.frame(.maximizeWidth, window: window))
        #expect(wide.minY == 200 && wide.height == 400)
        #expect(wide.minX == 0 && wide.width == 1440)
    }

    /// An off-screen window must not come back full-height and still off-screen.
    @Test func maximizeHeightAndWidthBringAStrayWindowBack() throws {
        let stray = CGRect(x: -900, y: -900, width: 200, height: 150)
        let tall = try #require(Self.frame(.maximizeHeight, window: stray))
        #expect(tall.minX == 0 && tall.width == 200)
        #expect(!tall.intersection(Self.mainScreen.visibleFrame).isNull)
        let wide = try #require(Self.frame(.maximizeWidth, window: stray))
        #expect(wide.minY == 0 && wide.height == 150)
        #expect(!wide.intersection(Self.mainScreen.visibleFrame).isNull)
    }

    @Test func centerKeepsTheSizeAndIsIdempotent() throws {
        let window = CGRect(x: 100, y: 200, width: 300, height: 400)
        let centred = try #require(Self.frame(.center, window: window))
        #expect(centred == CGRect(x: 570, y: 250, width: 300, height: 400))
        #expect(Self.frame(.center, window: centred) == centred)
    }

    /// A window larger than the screen must be clamped down, not centred off-screen.
    @Test func centerClampsAnOversizedWindowOntoTheScreen() throws {
        let centred = try #require(
            Self.frame(.center, window: CGRect(x: -500, y: -500, width: 3000, height: 2000)))
        #expect(centred.width <= 1440 && centred.height <= 900)
        #expect(Self.mainScreen.visibleFrame.contains(centred))
    }

    // MARK: Make Larger / Make Smaller

    @Test func makeLargerGrowsAroundTheCentre() throws {
        let larger = try #require(Self.frame(.makeLarger, window: Self.window))
        #expect(larger.width > Self.window.width && larger.height > Self.window.height)
        #expect(larger.midX == Self.window.midX && larger.midY == Self.window.midY)
    }

    @Test func makeSmallerShrinksAroundTheCentre() throws {
        let smaller = try #require(Self.frame(.makeSmaller, window: Self.window))
        #expect(smaller.midX == Self.window.midX && smaller.midY == Self.window.midY)
    }

    /// The check that justifies screen-relative steps: size-relative ones cannot round-trip.
    @Test(arguments: [
        (WindowCommand.ID.makeLarger, WindowCommand.ID.makeSmaller), (.makeSmaller, .makeLarger)
    ])
    func growingAndShrinkingReturnTheExactOriginal(
        _ first: WindowCommand.ID, _ second: WindowCommand.ID
    ) throws {
        let changed = try #require(Self.frame(first, window: Self.window))
        #expect(Self.frame(second, window: changed) == Self.window)
    }

    @Test func repeatedShrinkingSaturatesInsteadOfCollapsing() throws {
        var shrinking = Self.window
        for _ in 0..<40 { shrinking = try #require(Self.frame(.makeSmaller, window: shrinking)) }
        #expect(shrinking.width > 0 && shrinking.height > 0)
        #expect(Self.frame(.makeSmaller, window: shrinking) == shrinking)
    }

    @Test func repeatedGrowingConvergesOnTheMaximizedFrame() throws {
        var growing = Self.window
        for _ in 0..<40 { growing = try #require(Self.frame(.makeLarger, window: growing)) }
        #expect(growing == Self.mainScreen.visibleFrame)
        #expect(Self.frame(.makeLarger, window: growing) == growing)
    }

    @Test func growingRespectsTheGap() throws {
        var growing = Self.window
        for _ in 0..<40 { growing = try #require(Self.frame(.makeLarger, window: growing, gap: 12)) }
        let maximized = try #require(Self.frame(.maximize, gap: 12))
        #expect(growing == maximized)
    }

    // MARK: Nudges

    static let middle = CGRect(x: 300, y: 300, width: 600, height: 400)

    @Test(arguments: [WindowCommand.ID.moveLeft, .moveRight, .moveUp, .moveDown])
    func aNudgeLeavesTheSizeUntouched(_ command: WindowCommand.ID) {
        #expect(Self.frame(command, window: Self.middle)?.size == Self.middle.size)
    }

    @Test(arguments: [
        (WindowCommand.ID.moveLeft, CGRect(x: 228, y: 300, width: 600, height: 400)),
        (.moveUp, CGRect(x: 300, y: 255, width: 600, height: 400))
    ])
    func aNudgeMovesByFivePercentOfTheScreen(_ command: WindowCommand.ID, _ expected: CGRect) {
        #expect(Self.frame(command, window: Self.middle) == expected)
    }

    @Test(arguments: [(WindowCommand.ID.moveLeft, WindowCommand.ID.moveRight), (.moveUp, .moveDown)])
    func oppositeNudgesReturnTheOriginalPosition(_ first: WindowCommand.ID, _ second: WindowCommand.ID) throws
    {
        let moved = try #require(Self.frame(first, window: Self.middle))
        #expect(Self.frame(second, window: moved) == Self.middle)
    }

    @Test func nudgingEndsFlushAgainstTheCanvasEdge() throws {
        var sliding = Self.middle
        for _ in 0..<30 { sliding = try #require(Self.frame(.moveLeft, window: sliding)) }
        #expect(sliding.minX == 0)
        #expect(sliding.size == Self.middle.size)
        #expect(Self.frame(.moveLeft, window: sliding) == sliding, "a flush window nudges no further")
    }

    @Test func anOversizedWindowPinsToTheCanvasEdgeWhenNudged() throws {
        let overWide = CGRect(x: 100, y: 100, width: 2000, height: 400)
        let pinned = try #require(Self.frame(.moveLeft, window: overWide))
        #expect(pinned.minX == 0)
        #expect(pinned.size == overWide.size)
    }

    // MARK: Edges

    @Test(arguments: [
        (WindowCommand.ID.moveToLeftEdge, 0.0, CGRect(x: 0, y: 300, width: 600, height: 400)),
        (.moveToRightEdge, 0, CGRect(x: 840, y: 300, width: 600, height: 400)),
        (.moveToTopEdge, 0, CGRect(x: 300, y: 0, width: 600, height: 400)),
        (.moveToBottomEdge, 0, CGRect(x: 300, y: 500, width: 600, height: 400)),
        (.moveToLeftEdge, 12, CGRect(x: 12, y: 300, width: 600, height: 400)),
        (.moveToRightEdge, 12, CGRect(x: 828, y: 300, width: 600, height: 400)),
        (.moveToTopEdge, 12, CGRect(x: 300, y: 12, width: 600, height: 400)),
        (.moveToBottomEdge, 12, CGRect(x: 300, y: 488, width: 600, height: 400))
    ])
    func anEdgeMoveKeepsTheSizeAndTheOtherAxis(
        _ command: WindowCommand.ID, _ gap: CGFloat, _ expected: CGRect
    ) {
        #expect(Self.frame(command, window: Self.middle, gap: gap) == expected)
    }

    @Test func aWindowAboveTheDisplayComesBackOntoIt() {
        #expect(
            Self.frame(.moveToLeftEdge, window: CGRect(x: 300, y: -500, width: 600, height: 400))
                == CGRect(x: 0, y: 0, width: 600, height: 400))
    }

    @Test func anOversizedWindowPinsItsLeadingEdgeRatherThanLeavingTheDisplay() {
        #expect(
            Self.frame(.moveToRightEdge, window: CGRect(x: 100, y: 100, width: 2000, height: 400))
                == CGRect(x: 0, y: 100, width: 2000, height: 400))
    }

    @Test func aWindowWithNoAreaStaysPut() {
        #expect(Self.frame(.moveToRightEdge, window: .zero) == nil)
    }

    @Test func anEdgeIsTheHostDisplaysNotTheDesktops() throws {
        let onRight = CGRect(x: 2000, y: 300, width: 600, height: 400)
        let both = [Self.mainScreen, Self.largeRight]
        let left = try #require(Self.placement(.moveToLeftEdge, window: onRight, allScreens: both))
        #expect(left.screenID == Self.largeRight.id)
        #expect(left.frame == CGRect(x: 1440, y: 300, width: 600, height: 400))
        #expect(
            Self.frame(.moveToRightEdge, window: onRight, allScreens: both)
                == CGRect(x: 3400, y: 300, width: 600, height: 400))
    }

    // MARK: Restore

    @Test func restoreWithNoRecordedFrameDoesNothing() {
        #expect(Self.frame(.restore) == nil)
    }

    @Test func aValidRestoreFrameComesBackUntouched() {
        let recorded = CGRect(x: 123, y: 234, width: 456, height: 321)
        #expect(Self.frame(.restore, restore: recorded) == recorded)
    }

    @Test func aRestorePointStrandedOffEveryDisplayIsRecovered() throws {
        let stranded = CGRect(x: 9000, y: 9000, width: 400, height: 300)
        let recovered = try #require(Self.frame(.restore, restore: stranded))
        #expect(recovered.size == stranded.size)
        #expect(Self.mainScreen.visibleFrame.contains(recovered))
        #expect(recovered.midX == Self.mainScreen.visibleFrame.midX, "re-centred horizontally")
    }
}
