import Foundation
import Testing

@testable import Tinycast

extension LauncherSuite {
    @MainActor
    @Suite("Compact Bar")
    struct CompactBarTests {
        static let defaults = CommandID.defaultCompactBarCommands
        static let chosen: [CommandID] = [.quickAI, .searchEmoji, .mySchedule, .showNotes]
        static let key = AppSettingsKey.compactBarCommands.rawValue

        // MARK: The commands

        @Test func theAlwaysOnCommandsLeadTheDefault() {
            #expect(Self.defaults == [.clipboardHistory, .searchEmoji, .searchFiles, .searchQuicklinks])
        }

        @Test func eightDestinationsAreSupported() {
            #expect(CommandID.compactBarOptions.count == 8)
        }

        @Test func anEmptyListMeansNoShortcuts() {
            #expect(CommandID.compactBarCommands(from: []) == [])
        }

        @Test func everyAdditionalDestinationKeepsItsOrder() {
            #expect(CommandID.compactBarCommands(from: Self.chosen.map(\.rawValue)) == Self.chosen)
        }

        @Test(arguments: [
            ["unknown"], [CommandID.quit.rawValue],
            [CommandID.searchFiles.rawValue, CommandID.searchFiles.rawValue],
            CommandID.compactBarOptions.prefix(5).map(\.rawValue)
        ])
        func anInvalidCommandListIsRejectedWhole(_ identifiers: [String]) {
            #expect(CommandID.compactBarCommands(from: identifiers) == nil)
        }

        // MARK: The keyboard walk

        @Test(arguments: 0...CommandID.compactBarLimit)
        func theArrowsWalkFromSearchThroughEverySlotAndBack(_ count: Int) {
            let commands = Array(Self.defaults.prefix(count))
            var selection = CompactBarSelection()
            selection.move(by: -1, commands: commands)
            #expect(selection.command == nil, "Left stops at Search")
            for command in commands {
                selection.move(by: 1, commands: commands)
                #expect(selection.command == command, "Right follows the configured order")
            }
            selection.move(by: 1, commands: commands)
            #expect(selection.command == commands.last, "Right stops at the last visible slot")
            for _ in commands { selection.move(by: -1, commands: commands) }
            #expect(selection.command == nil, "Left returns to Search")
        }

        @Test func reorderingKeepsTheSelectedCommand() {
            var selection = CompactBarSelection(command: .searchFiles)
            selection.reconcile(commands: [.searchFiles, .clipboardHistory])
            #expect(selection.command == .searchFiles)
        }

        @Test func removingTheSelectedCommandReturnsToSearch() {
            var selection = CompactBarSelection(command: .searchFiles)
            selection.reconcile(commands: [.clipboardHistory])
            #expect(selection.command == nil)
        }

        @Test func anObsoleteSelectionStartsFromSearch() {
            var selection = CompactBarSelection(command: .showNotes)
            selection.move(by: 1, commands: Self.defaults)
            #expect(selection.command == Self.defaults.first)
        }

        // MARK: Preferences

        static func stored(in defaults: UserDefaults) -> [CommandID]? {
            defaults.stringArray(forKey: key).flatMap(CommandID.compactBarCommands(from:))
        }

        @Test func missingPreferencesUseTheDefaults() throws {
            let scratch = try ScratchDefaults("compact-bar")
            #expect((Self.stored(in: scratch.defaults) ?? Self.defaults) == Self.defaults)
        }

        @Test func identifiersRoundTripThroughPreferences() throws {
            let scratch = try ScratchDefaults("compact-bar")
            scratch.defaults.set(Self.chosen.map(\.rawValue), forKey: Self.key)
            #expect(Self.stored(in: scratch.defaults) == Self.chosen)
        }

        @Test func anExplicitlyEmptyPreferenceStaysEmpty() throws {
            let scratch = try ScratchDefaults("compact-bar")
            scratch.defaults.set([String](), forKey: Self.key)
            #expect(Self.stored(in: scratch.defaults) == [])
        }

        // MARK: settings.json

        /// Holds the value the way `AppSettings` does; `accept` restates the schema's rule for the key.
        @MainActor
        final class Holder {
            var commands = CommandID.defaultCompactBarCommands

            var binding: SettingsFileBinding {
                SettingsFileBinding(.compactBarCommands, self, \.commands) {
                    CommandID.validCompactBarCommands($0) ? $0 : nil
                }
            }
        }

        @Test func theBindingAcceptsTheConfiguredOrder() {
            let holder = Holder()
            #expect(holder.binding.write(Self.chosen.settingsJSON).isEmpty)
            #expect(holder.commands == Self.chosen)
        }

        @Test func theBindingAcceptsZeroShortcuts() {
            let holder = Holder()
            #expect(holder.binding.write(.array([])).isEmpty)
            #expect(holder.commands.isEmpty)
        }

        @Test func aSettingsFileRoundTripKeepsTheIdentifiers() throws {
            let holder = Holder()
            holder.commands = Self.chosen
            let encoded = SettingsFileFormat.render([.compactBarCommands: holder.binding.read()])
            let decoded = try SettingsFileFormat.parse(encoded)
            #expect(decoded.values[.compactBarCommands] == Self.chosen.settingsJSON)
        }

        @Test(arguments: [
            SettingsFileJSON.array([.string("unknown")]),
            .array([.string(CommandID.quit.rawValue)]),
            .array([.string(CommandID.quickAI.rawValue), .string(CommandID.quickAI.rawValue)]),
            Array(CommandID.compactBarOptions.prefix(5)).settingsJSON,
            .bool(false)
        ])
        func anInvalidSettingLeavesTheConfigurationIntact(_ json: SettingsFileJSON) {
            let holder = Holder()
            holder.commands = Self.chosen
            #expect(!holder.binding.write(json).isEmpty)
            #expect(holder.commands == Self.chosen)
        }
    }
}
