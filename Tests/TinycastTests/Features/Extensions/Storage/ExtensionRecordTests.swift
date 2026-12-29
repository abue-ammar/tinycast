import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Storage {
    @Suite("Records")
    struct ExtensionRecordTests {
        private static let preferences = [
            ExtensionManifest.Preference(name: "city", title: "City", kind: .text),
            ExtensionManifest.Preference(name: "key", title: "Key", kind: .secret),
            ExtensionManifest.Preference(name: "short", title: "Short", kind: .checkbox),
            ExtensionManifest.Preference(
                name: "units", title: "Units", kind: .dropdown(options: ["metric", "imperial"]))
        ]

        private static func required(
            _ kind: ExtensionManifest.Preference.Kind
        ) -> [ExtensionManifest.Preference] {
            [ExtensionManifest.Preference(name: "it", title: "It", isRequired: true, kind: kind)]
        }

        // MARK: What a run is sent

        @Test func aRunIsSentEveryValueItsPreferenceAccepts() {
            let record = ExtensionRecord(
                preferences: ["city": .text("Dhaka"), "short": .bool(true), "units": .text("metric")])
            let values = record.values(for: Self.preferences, secrets: ["key": "abc"])
            #expect(
                values == [
                    "city": .text("Dhaka"), "key": .text("abc"), "short": .bool(true),
                    "units": .text("metric")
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

        @Test func eachPreferenceScopeHasItsOwnValuesAndSecrets() {
            let label = ExtensionManifest.Preference(
                name: "label", title: "Label", isRequired: true, kind: .text, defaultValue: .text("Default"))
            let credential = ExtensionManifest.Preference(
                name: "credential", title: "Credential", isRequired: true, kind: .secret)
            let record = ExtensionRecord(
                preferences: ["label": .text("Shared"), "second/label": .text("Second")])
            let secrets = ["credential": "Shared credential", "first/credential": "First credential"]

            #expect(
                record.values(for: [label, credential], secrets: secrets) == [
                    "label": .text("Shared"), "credential": .text("Shared credential")
                ])
            #expect(
                record.values(for: [label, credential], command: "first", secrets: secrets) == [
                    "label": .text("Default"), "credential": .text("First credential")
                ])
            #expect(
                record.values(for: [label, credential], command: "second", secrets: secrets) == [
                    "label": .text("Second")
                ])
            #expect(!record.lacksRequired([label, credential], command: "first", secrets: secrets))
            #expect(record.lacksRequired([label, credential], command: "second", secrets: secrets))
        }

        @Test func defaultsApplyUntilAValidOverrideExists() {
            let flag = ExtensionManifest.Preference(
                name: "flag", title: "Flag", kind: .checkbox, defaultValue: .bool(true))
            let units = ExtensionManifest.Preference(
                name: "units", title: "Units", isRequired: true,
                kind: .dropdown(options: ["metric", "imperial"]),
                defaultValue: .text("metric"))
            var record = ExtensionRecord(preferences: ["units": .text("old")])

            #expect(
                record.values(for: [flag, units], secrets: [:]) == [
                    "flag": .bool(true), "units": .text("metric")
                ]
            )
            #expect(!record.lacksRequired([units], secrets: [:]))
            record[isOn: "flag"] = false
            record[text: "units"] = "imperial"
            #expect(
                record.values(for: [flag, units], secrets: [:]) == [
                    "flag": .bool(false), "units": .text("imperial")
                ])
        }

        @Test func typedArgumentsValidateChoicesAndApplyDefaults() {
            let command = ExtensionManifest.Command(
                name: "inspect", title: "Inspect", mode: .view,
                arguments: [
                    .init(
                        name: "mode", title: "Mode", isRequired: true, kind: .choice,
                        options: ["brief", "full"], defaultValue: "brief"),
                    .init(name: "tag", title: "Tag", defaultValue: "Draft"),
                    .init(name: "token", title: "Token", isRequired: true, kind: .secure)
                ])
            let input = ["mode": "unknown", "tag": "   ", "token": "  synthetic  ", "extra": "ignored"]
            #expect(command.missingArgument(in: [:])?.name == "token")
            #expect(command.missingArgument(in: input) == nil)
            #expect(
                command.suppliedArguments(in: input) == [
                    "mode": "brief", "tag": "Draft", "token": "  synthetic  "
                ])
            #expect(
                command.suppliedArguments(in: ["mode": "full", "tag": "Private"]) == [
                    "mode": "full", "tag": "Private"
                ])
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
            icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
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

        @Test func disablingStopsBackgroundWorkAndKeepsTheCommandSwitches() throws {
            let original = ExtensionRecord(menuBarCommands: ["now"], backgroundRefresh: ["sync": true])
            var disabled = original
            disabled.isEnabled = false
            let data = try JSONEncoder().encode(disabled)
            var restored = try JSONDecoder().decode(ExtensionRecord.self, from: data)
            #expect(restored.shownMenuBarCommands(of: Self.background).isEmpty)
            #expect(restored.refreshIntervals(of: Self.background).isEmpty)
            restored.isEnabled = true
            #expect(restored == original)
            #expect(restored.refreshIntervals(of: Self.background) == ["now": .minimum, "sync": Self.hourly])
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
}
