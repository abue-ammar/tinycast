import Foundation
import Testing

@testable import Tinycast

struct ExtensionRecordTests {
    private static let preferences = [
        ExtensionManifest.Preference(name: "city", title: "City", kind: .text),
        ExtensionManifest.Preference(name: "key", title: "Key", kind: .secret),
        ExtensionManifest.Preference(name: "short", title: "Short", kind: .checkbox),
        ExtensionManifest.Preference(
            name: "units", title: "Units", kind: .dropdown(options: ["metric", "imperial"]))
    ]

    private static func required(_ kind: ExtensionManifest.Preference.Kind) -> [ExtensionManifest.Preference]
    {
        [ExtensionManifest.Preference(name: "it", title: "It", isRequired: true, kind: kind)]
    }

    // MARK: What a run is sent

    @Test func aRunIsSentEveryValueItsPreferenceAccepts() {
        let record = ExtensionRecord(
            preferences: ["city": .text("Dhaka"), "short": .bool(true), "units": .text("metric")])
        let values = record.values(for: Self.preferences, secrets: ["key": "abc"])
        #expect(
            values == [
                "city": .text("Dhaka"), "key": .text("abc"), "short": .bool(true), "units": .text("metric")
            ])
    }

    @Test(arguments: [
        ("city", ExtensionWire.Value.bool(true)), ("city", .text("")), ("short", .text("yes")),
        ("units", .text("kelvin")), ("removed", .text("left over"))
    ])
    func aValueThatNoLongerFitsIsNotSent(_ name: String, _ value: ExtensionWire.Value) {
        let record = ExtensionRecord(preferences: [name: value])
        #expect(record.values(for: Self.preferences, secrets: [:]).isEmpty)
    }

    @Test func aSecretIsNeverReadFromTheRecord() {
        let record = ExtensionRecord(preferences: ["key": .text("in the file")])
        #expect(record.values(for: Self.preferences, secrets: [:]).isEmpty)
    }

    // MARK: Required preferences

    @Test(arguments: [
        ExtensionManifest.Preference.Kind.text, .secret, .dropdown(options: ["metric"])
    ])
    func anUnsetRequiredPreferenceIsMissing(_ kind: ExtensionManifest.Preference.Kind) {
        #expect(ExtensionRecord().lacksRequired(Self.required(kind), secrets: [:]))
    }

    @Test func aRequiredDropdownWhoseChoiceIsGoneIsMissing() {
        let record = ExtensionRecord(preferences: ["it": .text("kelvin")])
        #expect(record.lacksRequired(Self.required(.dropdown(options: ["metric"])), secrets: [:]))
    }

    @Test func anUnsetRequiredCheckboxIsOffNotMissing() {
        #expect(!ExtensionRecord().lacksRequired(Self.required(.checkbox), secrets: [:]))
    }

    @Test func aSetRequiredPreferenceIsNotMissing() {
        let record = ExtensionRecord(preferences: ["it": .text("Dhaka")])
        #expect(!record.lacksRequired(Self.required(.text), secrets: [:]))
        #expect(!ExtensionRecord().lacksRequired(Self.required(.secret), secrets: ["it": "abc"]))
    }

    @Test func anUnsetOptionalPreferenceIsNotMissing() {
        #expect(!ExtensionRecord().lacksRequired(Self.preferences, secrets: [:]))
    }

    // MARK: Switches

    @Test func aMenuBarCommandIsHiddenUntilItIsSwitchedOn() {
        var record = ExtensionRecord()
        #expect(!record[showsInMenuBar: "clock"])
        record[showsInMenuBar: "clock"] = true
        #expect(record[showsInMenuBar: "clock"])
        record[showsInMenuBar: "clock"] = false
        #expect(!record[showsInMenuBar: "clock"])
    }

    @Test(arguments: [(ExtensionManifest.Command.Mode.menuBar, true), (.noView, false)])
    func backgroundRefreshFollowsTheModeUntilItIsSwitched(
        _ mode: ExtensionManifest.Command.Mode, _ isOn: Bool
    ) {
        var record = ExtensionRecord()
        #expect(record[refreshes: "clock", mode: mode] == isOn)
        record[refreshes: "clock", mode: mode] = !isOn
        #expect(record[refreshes: "clock", mode: mode] == !isOn)
    }

    // MARK: Menu bar and background

    private static let hourly = ExtensionManifest.Interval(seconds: 3_600)
    private static let background = ExtensionManifest(
        id: "weather", name: "Weather", version: "1.0.0", description: "A test extension.",
        author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
        icon: "assets/icon.png", permissions: [], preferences: [],
        commands: [
            ExtensionManifest.Command(name: "open", title: "Open", mode: .view),
            ExtensionManifest.Command(name: "now", title: "Now", mode: .menuBar, interval: .minimum),
            ExtensionManifest.Command(name: "sync", title: "Sync", mode: .noView, interval: Self.hourly)
        ])

    @Test func nothingShowsOrRefreshesUntilSwitchedOn() {
        let record = ExtensionRecord()
        #expect(record.shownMenuBarCommands(of: Self.background).isEmpty)
        #expect(record.refreshIntervals(of: Self.background).isEmpty)
    }

    @Test func aShownMenuBarCommandRefreshesOnItsInterval() {
        let record = ExtensionRecord(menuBarCommands: ["now"])
        #expect(record.shownMenuBarCommands(of: Self.background).map(\.name) == ["now"])
        #expect(record.refreshIntervals(of: Self.background) == ["now": .minimum])
    }

    @Test func aShownMenuBarCommandSwitchedOffDoesNotRefresh() {
        let record = ExtensionRecord(menuBarCommands: ["now"], backgroundRefresh: ["now": false])
        #expect(record.refreshIntervals(of: Self.background).isEmpty)
    }

    @Test func aHiddenMenuBarCommandNeverRefreshes() {
        let record = ExtensionRecord(backgroundRefresh: ["now": true])
        #expect(record.refreshIntervals(of: Self.background).isEmpty)
    }

    @Test func aNoViewCommandRefreshesOnceSwitchedOn() {
        let record = ExtensionRecord(backgroundRefresh: ["sync": true])
        #expect(record.refreshIntervals(of: Self.background) == ["sync": Self.hourly])
    }

    @Test func onlyAMenuBarCommandShowsInTheMenuBar() {
        let record = ExtensionRecord(menuBarCommands: ["open", "sync", "gone"])
        #expect(record.shownMenuBarCommands(of: Self.background).isEmpty)
    }

    @Test func clearingATextPreferenceUnsetsIt() {
        var record = ExtensionRecord()
        record[text: "city"] = "Dhaka"
        record[text: "city"] = ""
        #expect(record == ExtensionRecord())
    }

    // MARK: Permissions

    @Test(arguments: [
        (ExtensionPermission.network, false), (.clipboardRead, false), (.paste, true),
        (.accessibility, true)
    ])
    func onlyPasteAndAccessibilityNeedTheGrant(_ permission: ExtensionPermission, _ needsIt: Bool) {
        #expect(permission.needsAccessibility == needsIt)
    }
}
