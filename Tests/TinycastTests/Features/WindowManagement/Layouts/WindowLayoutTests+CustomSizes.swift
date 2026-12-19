import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite.WindowLayoutTests {
    typealias Dimension = CustomWindowSize.Dimension

    static func customSize(
        _ name: String = "Wide", width: Dimension = .init(1200, .points),
        height: Dimension = .init(800, .points),
        anchor: WindowLayoutAnchor = .center, offset: CustomWindowSize.Offset = .zero
    ) -> CustomWindowSize {
        CustomWindowSize(name: name, width: width, height: height, anchor: anchor, offset: offset)
    }

    // MARK: The record

    @Test func aCustomSizesEntryIDIsNamespacedAndRoundTrips() {
        let size = Self.customSize()
        #expect(size.entryID.hasPrefix("window-size:"))
        #expect(CustomWindowSize.id(fromEntryID: size.entryID) == size.id)
        #expect(CustomWindowSize.id(fromEntryID: WindowLayout(name: "x").entryID) == nil, "a layout's id")
    }

    @Test(arguments: [
        (customSize(height: .init(60, .percent)), "1200 pt × 60% · Center"),
        (customSize(width: .init(33.3333, .percent)), "33.3333% × 800 pt · Center"),
        (customSize(offset: .init(x: 20, y: -10)), "1200 pt × 800 pt · Center · Offset 20, -10 pt")
    ])
    func theSummaryNamesBothLengthsThePositionAndAnyOffset(_ size: CustomWindowSize, _ expected: String) {
        #expect(size.summary == expected)
    }

    @Test func customSizesOrderCaseInsensitivelyByName() {
        #expect(CustomWindowSize.precedes(Self.customSize("alpha"), Self.customSize("Beta")))
    }

    @Test func aCustomSizeRoundTripsThroughCodable() throws {
        let size = Self.customSize(offset: .init(x: 12, y: -34))
        let data = try JSONEncoder().encode(size)
        #expect(try JSONDecoder().decode(CustomWindowSize.self, from: data) == size)
    }

    @Test func aSizeStoredBeforeOffsetsDecodesWithNone() throws {
        let data = try JSONEncoder().encode(Self.customSize(offset: .init(x: 12, y: -34)))
        var stored = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        stored["offset"] = nil
        let legacy = try JSONSerialization.data(withJSONObject: stored)
        #expect(try JSONDecoder().decode(CustomWindowSize.self, from: legacy).offset == .zero)
    }

    // MARK: Dimensions

    @Test(arguments: ["33.3333", "33,3333"])
    func onlyPercentagesAcceptDecimalInput(_ text: String) {
        #expect(Dimension.Unit.percent.inputValue(text) == 33.3333)
        #expect(Dimension.Unit.points.inputValue(text) == nil)
    }

    @Test(arguments: ["33.3.3", "33,3.3", "NaN", "inf", "1e2", "33%"])
    func malformedPercentagesAreRefused(_ text: String) {
        #expect(Dimension.Unit.percent.inputValue(text) == nil)
    }

    @Test(arguments: [
        (Dimension(0, .percent), 1), (Dimension(250, .percent), 100), (Dimension(99_999, .points), 16_000),
        (Dimension(-5, .points), 1), (Dimension(500.5, .points), 501),
        (Dimension(100.1, .percent), 100), (Dimension(0.9, .percent), 1)
    ])
    func aDimensionClampsIntoItsUnitsRange(_ dimension: Dimension, _ expected: Double) {
        #expect(dimension.value == expected)
    }

    @Test(arguments: [
        (Dimension(1200, .points), 1000.0, 1000.0), (Dimension(1, .percent), 50, 1),
        (Dimension(25, .percent), 1440, 360)
    ])
    func aLengthIsTakenOfTheBoxAndNeverExceedsItOrFallsBelowAPoint(
        _ dimension: Dimension, _ box: CGFloat, _ expected: CGFloat
    ) {
        #expect(dimension.length(in: box) == expected)
    }

    @Test(arguments: [
        (Dimension(50, .percent), Dimension.Unit.points, 1440.0, Dimension(720, .points)),
        (Dimension(720, .points), .percent, 1440, Dimension(50, .percent)),
        (Dimension(480, .points), .percent, 1440, Dimension(33.3333, .percent)),
        (Dimension(33.3333, .percent), .points, 1440, Dimension(480, .points)),
        (Dimension(3000, .points), .percent, 1440, Dimension(100, .percent)),
        (Dimension(40, .percent), .percent, 1440, Dimension(40, .percent)),
        (Dimension(40, .percent), .points, 0, Dimension(40, .points))
    ])
    func aDimensionConvertsAgainstTheReference(
        _ dimension: Dimension, _ unit: Dimension.Unit, _ reference: CGFloat, _ expected: Dimension
    ) {
        #expect(dimension.converted(to: unit, in: reference) == expected)
    }

    // MARK: Frames

    @Test(
        arguments: [
            (WindowLayoutAnchor.left, WindowCommand.ID.firstThird),
            (.center, .centerThird), (.right, .lastThird)
        ], screens)
    func aFractionalCustomWidthMatchesTheBuiltInThird(
        _ tile: (WindowLayoutAnchor, WindowCommand.ID), _ screen: Screen
    ) throws {
        let (anchor, command) = tile
        let size = Self.customSize(
            width: .init(33.3333, .percent), height: .init(100, .percent), anchor: anchor)
        let input = WindowPlacementEngine.Input(
            command: command, windowFrame: screen.visibleFrame, screens: [screen])
        let third = try #require(WindowPlacementEngine.placement(for: input))
        #expect(size.frame(in: screen.visibleFrame, gap: 0) == third.frame)
    }

    @Test(
        arguments: [
            (customSize(), mainScreen.visibleFrame, 0.0, CGRect(x: 120, y: 50, width: 1200, height: 800)),
            (
                customSize(width: .init(50, .percent), height: .init(50, .percent), anchor: .topLeft),
                mainScreen.visibleFrame, 0, CGRect(x: 0, y: 0, width: 720, height: 450)
            ),
            (
                customSize(width: .init(5000, .points), height: .init(5000, .points)),
                mainScreen.visibleFrame, 0,
                mainScreen.visibleFrame
            ),
            (
                customSize(width: .init(50, .percent), height: .init(50, .percent), anchor: .bottomRight),
                mainScreen.visibleFrame, 10, CGRect(x: 720, y: 450, width: 710, height: 440)
            ),
            (
                customSize(width: .init(1000, .points), height: .init(500, .points), anchor: .right),
                rightScreen.visibleFrame, 0, CGRect(x: 3000, y: 183, width: 1000, height: 500)
            ),
            (
                customSize(anchor: .left), leftScreen.visibleFrame, 0,
                CGRect(x: -1920, y: 53, width: 1200, height: 800)
            ),
            (
                customSize(offset: .init(x: 30, y: -20)), mainScreen.visibleFrame, 0,
                CGRect(x: 150, y: 30, width: 1200, height: 800)
            ),
            (
                customSize(anchor: .topLeft, offset: .init(x: -50, y: 4000)), mainScreen.visibleFrame, 0,
                CGRect(x: 0, y: 100, width: 1200, height: 800)
            )
        ] as [(CustomWindowSize, CGRect, CGFloat, CGRect)])
    func aCustomSizeResolvesToItsExactFrame(
        _ size: CustomWindowSize, _ visible: CGRect, _ gap: CGFloat, _ expected: CGRect
    ) {
        #expect(size.frame(in: visible, gap: gap) == expected)
    }

    @Test func aDisplayWithNoVisibleWidthYieldsNoCustomFrame() {
        #expect(Self.customSize().frame(in: CGRect(x: 0, y: 0, width: 0, height: 900), gap: 0) == nil)
    }

    @Test(arguments: WindowLayoutAnchor.allCases, [0, 8, .nan, 1e6] as [CGFloat])
    func aCustomSizeStaysOnTheDisplayAtAnyAnchorAndGap(_ anchor: WindowLayoutAnchor, _ gap: CGFloat) throws {
        let visible = Self.mainScreen.visibleFrame
        let frame = try #require(Self.customSize(anchor: anchor).frame(in: visible, gap: gap))
        #expect(visible.contains(frame))
        #expect(frame.width >= 1 && frame.height >= 1)
    }

    // MARK: Placement

    @Test func aCustomSizeResizesOnTheWindowsOwnDisplayAnchoredWhereChosen() throws {
        let window = CGRect(x: 2000, y: 100, width: 400, height: 300)
        let placement = try #require(
            Self.customSize(anchor: .topRight).placement(
                for: window, screens: [Self.mainScreen, Self.rightScreen], gap: 0))
        #expect(placement.screenID == Self.rightScreen.id)
        #expect(placement.resizes)
        #expect(
            placement.anchor == WindowLayoutAnchor.topRight.placement, "a refused shrink re-anchors there")
        #expect(placement.frame == CGRect(x: 2800, y: -275, width: 1200, height: 800))
    }

    @Test func noDisplaysMeansNowhereForACustomSizeToGo() {
        #expect(
            Self.customSize().placement(
                for: CGRect(x: 2000, y: 100, width: 400, height: 300), screens: [], gap: 0) == nil)
    }
}
