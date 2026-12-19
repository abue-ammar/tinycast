import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite.WindowLayoutTests {
    static let onMain = [target(mainScreen, 1)]
    static let halves = layout(
        entries: [
            entry(width: 0.5, height: 1, anchor: .topLeft), entry(width: 0.5, height: 1, anchor: .topRight)
        ])
    static let leftWindow = WindowLayoutWindow(
        handle: 1, bundleID: "com.example.app", frame: CGRect(x: 0, y: 0, width: 720, height: 900))
    static let rightWindow = WindowLayoutWindow(
        handle: 2, bundleID: "com.example.app", frame: CGRect(x: 720, y: 0, width: 720, height: 900))

    // MARK: Displays

    @Test func anAbsentDisplaySkipsItsEntryAndTheSummaryNamesTheCause() {
        let plan = WindowLayoutPlan.make(
            layout: Self.layout(entries: [Self.entry(display: 1), Self.entry(display: 2)]),
            screens: Self.onMain,
            windows: [], preferredGap: 0)
        #expect(plan.placements.count == 1, "the connected display still places")
        #expect(plan.skipped.count == 1)
        #expect(plan.skipped.first?.reason == .displayDisconnected(name: "Display 2"), "the stored display")
        #expect(plan.skippedSummary == String(localized: "\(1) displays not connected"))
    }

    @Test func noDisplayPlacesNothingAndCountsEverySkip() {
        let plan = WindowLayoutPlan.make(
            layout: Self.layout(entries: [Self.entry(display: 1), Self.entry(display: 2)]), screens: [],
            windows: [],
            preferredGap: 0)
        #expect(plan.placements.isEmpty)
        #expect(plan.skippedSummary == "2 displays not connected")
    }

    @Test func displayMatchingIgnoresCase() {
        let mixedCase = WindowLayout(
            name: "Office",
            entries: [
                WindowLayoutEntry(
                    bundleID: "com.example.app",
                    display: WindowLayoutDisplay(uuid: "uuid-1", name: "Display 1"))
            ])
        let plan = WindowLayoutPlan.make(
            layout: mixedCase, screens: Self.onMain, windows: [], preferredGap: 0)
        #expect(plan.placements.count == 1)
    }

    // MARK: Windows

    /// The nearest window wins, so an already-correct desktop is a no-op.
    @Test func eachEntryBindsTheNearestWindow() {
        let plan = WindowLayoutPlan.make(
            layout: Self.halves, screens: Self.onMain, windows: [Self.leftWindow, Self.rightWindow],
            preferredGap: 0)
        #expect(plan.placements.map(\.source) == [.existing(handle: 1), .existing(handle: 2)])
    }

    @Test func shufflingTheInventoryCannotChangeThePlan() {
        let plan = WindowLayoutPlan.make(
            layout: Self.halves, screens: Self.onMain, windows: [Self.leftWindow, Self.rightWindow],
            preferredGap: 0)
        let shuffled = WindowLayoutPlan.make(
            layout: Self.halves, screens: Self.onMain, windows: [Self.rightWindow, Self.leftWindow],
            preferredGap: 0)
        #expect(shuffled == plan)
    }

    @Test func anUnreadableApplicationNeverBecomesALaunchOrFocusTarget() {
        let blocked = Self.entry(bundleID: "blocked", argument: "https://example.org/")
        let slow = Self.entry(bundleID: "slow")
        let allowed = Self.entry()
        var layout = Self.layout(entries: [blocked, slow, allowed])
        layout.frontmostEntryID = blocked.id
        let plan = WindowLayoutPlan.make(
            layout: layout, screens: Self.onMain, windows: [Self.leftWindow], preferredGap: 0,
            unavailableApps: ["blocked", "slow"])
        #expect(plan.opens.isEmpty)
        #expect(plan.placements.map(\.source) == [.existing(handle: 1)])
        #expect(plan.skipped.map(\.entryID) == [blocked.id, slow.id])
        #expect(plan.frontmostEntryID == nil)
    }

    @Test func anUnlaunchedAppOpensOnceAndItsSecondWindowHasNothingToBind() {
        let plan = WindowLayoutPlan.make(
            layout: Self.halves, screens: Self.onMain, windows: [], preferredGap: 0)
        #expect(plan.opens.count == 1)
        #expect(plan.skipped.first?.reason == .duplicateTarget)
    }

    @Test func oneExistingWindowBindsAndTheShortfallLaunches() {
        let plan = WindowLayoutPlan.make(
            layout: Self.halves, screens: Self.onMain, windows: [Self.leftWindow], preferredGap: 0)
        #expect(plan.placements.map(\.source) == [.existing(handle: 1), .launch])
    }

    @Test func eachDistinctArgumentOpensItsOwnWindowAndARepeatIsOne() {
        let arguments = Self.layout(
            entries: [
                Self.entry(argument: "~/Documents"), Self.entry(argument: "~/Downloads"),
                Self.entry(argument: "~/Documents")
            ])
        let plan = WindowLayoutPlan.make(
            layout: arguments, screens: Self.onMain, windows: [Self.leftWindow], preferredGap: 0)
        #expect(plan.opens.count == 2)
        #expect(plan.skipped.map(\.reason) == [.duplicateTarget])
    }

    // MARK: Shape

    @Test func aPlacementNamesItsDisplayAndTheGappedBoxTheRunnerReClampsInto() {
        let plan = WindowLayoutPlan.make(
            layout: Self.layout(entries: [Self.entry()], gap: true), screens: Self.onMain, windows: [],
            preferredGap: 16)
        #expect(plan.placements.first?.screenID == Self.mainScreen.id)
        #expect(plan.placements.first?.canvas == WindowLayoutGeometry.box(Self.mainScreen, gap: 16))
    }

    @Test func optingOutOfTheGapIgnoresThePreferredOneEntirely() {
        let plan = WindowLayoutPlan.make(
            layout: Self.layout(entries: [Self.entry()], gap: false), screens: Self.onMain, windows: [],
            preferredGap: 16)
        #expect(plan.placements.first?.frame == Self.mainScreen.visibleFrame)
    }

    // MARK: Frontmost

    static let placedEntry = entry(display: 1)
    static let absentEntry = entry(bundleID: "com.example.other", display: 2)
    static let duplicateEntry = entry()

    @Test func aPlacedFrontmostEntryIsCarried() {
        #expect(Self.frontmost(Self.placedEntry.id) == Self.placedEntry.id)
    }

    @Test(arguments: [nil, absentEntry.id, duplicateEntry.id, UUID()] as [UUID?])
    func aMarkWithNothingPlacedToFocusFocusesNothing(_ mark: UUID?) {
        #expect(Self.frontmost(mark) == nil)
    }

    static func frontmost(_ mark: UUID?) -> UUID? {
        let layout = WindowLayout(
            name: "Office", entries: [placedEntry, absentEntry, duplicateEntry], frontmostEntryID: mark)
        return WindowLayoutPlan.make(layout: layout, screens: onMain, windows: [], preferredGap: 0)
            .frontmostEntryID
    }

    // MARK: Codable

    @Test func aLayoutRoundTripsThroughJSONUnchanged() throws {
        let marked = Self.entry(bundleID: "com.example.other", display: 2, argument: "https://example.com")
        let layout = WindowLayout(
            name: "Office", iconSymbol: "star", usesPreferredGap: false,
            entries: [
                Self.entry(width: 0.25, height: 0.75, anchor: .bottomLeft, offset: CGPoint(x: -8, y: 12)),
                marked
            ], frontmostEntryID: marked.id)
        let data = try JSONEncoder().encode(layout)
        #expect(try JSONDecoder().decode(WindowLayout.self, from: data) == layout)
    }

    @Test(arguments: WindowLayoutAnchor.allCases)
    func anAnchorRoundTripsThroughJSON(_ anchor: WindowLayoutAnchor) throws {
        let data = try JSONEncoder().encode(anchor)
        #expect(try JSONDecoder().decode(WindowLayoutAnchor.self, from: data) == anchor)
    }

    @Test func aMinimalHandWrittenPayloadDecodesWithDefaults() throws {
        let minimal = """
            [{"name": "Bare", "entries": [{"bundleID": "com.example.app",
              "display": {"uuid": "UUID-1"}}]}]
            """
        let layout = try #require(
            try JSONDecoder().decode([WindowLayout].self, from: Data(minimal.utf8)).first)
        let entry = try #require(layout.entries.first)
        #expect(layout.usesPreferredGap, "an absent gap flag defaults on")
        #expect(layout.frontmostEntryID == nil)
        #expect(entry.widthFraction == 1 && entry.heightFraction == 1, "fractions default full")
        #expect(entry.anchor == .center)
        #expect(entry.offset == .zero)
        #expect(entry.display.name == "Display", "an absent display name has a fallback")
    }
}
