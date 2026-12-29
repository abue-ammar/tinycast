import Foundation
import Testing

@testable import Tinycast

extension SettingsSuite {
    @MainActor
    @Suite("Installed extension pages")
    struct ExtensionSettingsTests {
        private let manifest: ExtensionManifest = {
            let field = ExtensionManifest.Preference(
                name: "name", title: "Display name", isRequired: true, kind: .text)
            return ExtensionManifest(
                id: "sample", name: "Example", version: "1.0.0", description: "Test",
                author: .init(name: "Author", github: "author"), categories: [],
                icon: .init(symbol: "clock", tint: .blue), permissions: [], preferences: [field],
                commands: [
                    .init(name: "timer", title: "Timer", mode: .view, preferences: [field]),
                    .init(
                        name: "clock", title: "Clock", mode: .menuBar, preferences: [field],
                        keywords: ["timepiece"])
                ])
        }()

        @Test func searchDistinguishesFieldsWithTheSameTitleAndResolvesAliases() throws {
            let id = ExtensionCommandID(extensionID: manifest.id, command: "clock")
            let entries = manifest.settingsEntries(aliases: [id.entryID: "ticktock"])
            #expect(Set(entries.map(\.id)).count == entries.count)
            let results = SettingsSearchCatalog.results(for: "example clock display", including: entries)
            let match = try #require(results.first)
            #expect(match.breadcrumb == "Example › Clock")
            #expect(
                match.target
                    == .installed(
                        .init(id: manifest.id, section: .preferences, command: "clock", preference: "name")))
            for term in ["timepiece", "ticktock"] {
                let hits = SettingsSearchCatalog.results(for: term, including: entries)
                #expect(hits.contains { $0.target == .installed(.init(id: manifest.id, command: "clock")) })
            }
        }

        @Test func menuOnlyExtensionHasAPreferencesDestination() {
            let menu = ExtensionManifest(
                id: "clock", name: "Clock", version: manifest.version, description: "Test",
                author: manifest.author, categories: [], icon: manifest.icon, permissions: [],
                preferences: [], commands: [.init(name: "time", title: "Time", mode: .menuBar)])
            let page = ExtensionPage(id: menu.id, section: .preferences, command: "time")
            #expect(menu.settingsEntries(aliases: [:]).contains { $0.target == .installed(page) })
            #expect(manifest.preferencesPage == ExtensionPage(id: manifest.id, section: .preferences))
            #expect(!ExtensionManifest.Command(name: "regular", title: "Regular", mode: .view).hasSettings)
        }

        @Test func openingMissingPreferencesChoosesTheirOwner() throws {
            var record = ExtensionRecord()
            let command = try #require(manifest.commands.last)
            func destination() -> ExtensionPage? {
                record.missingSettings(for: manifest, command: command, secrets: [:])
            }
            #expect(destination() == ExtensionPage(id: manifest.id, section: .preferences))
            record[text: "name"] = "Test"
            #expect(destination() == ExtensionPage(id: manifest.id, section: .preferences, command: "clock"))
            record[text: "clock/name"] = "Local"
            #expect(destination() == nil)
        }

        @Test func backRestoresTheTopOfTheSameExtensionAfterASectionJump() {
            let navigation = SettingsNavigationState(tab: .extensions)
            let top = SettingsTarget.installed(ExtensionPage(id: manifest.id))
            navigation.select(.extensions, revealing: top)
            for section in [ExtensionPage.Section.preferences, .about] {
                let target = SettingsTarget.installed(ExtensionPage(id: manifest.id, section: section))
                navigation.select(.extensions, revealing: target)
                #expect(navigation.scrollRequest?.target == target)
                navigation.goBack()
                #expect(navigation.scrollRequest?.target == top)
            }
        }

        @Test func uninstallDoesNotLeaveTwoManagePagesInHistory() {
            var history = SettingsHistory(current: .general)
            for _ in 0..<2 {
                history.select(.extensions)
                history.select(.extensions, page: ExtensionPage(id: "sample"))
            }
            history.removeExtension("sample")
            #expect(history.current == .extensions)
            history.goBack()
            #expect(history.current == .general)
        }

        @Test func failedUninstallKeepsThePageUntilTheBundleIsRemoved() {
            let navigation = SettingsNavigationState(tab: .general)
            let page = ExtensionPage(id: manifest.id, command: "timer")
            navigation.select(.extensions, revealing: .installed(page))
            navigation.finishedUninstall(of: manifest, outcome: .failure)
            #expect(navigation.extensionPage == page)
            #expect(navigation.scrollRequest?.target == .installed(page))
            #expect(navigation.extensionFailure == "Example couldn't be uninstalled.")

            navigation.extensionFailure = nil
            navigation.finishedUninstall(of: manifest, outcome: .cleanupFailed)
            #expect(navigation.extensionPage == nil)
            #expect(navigation.scrollRequest == nil)
            #expect(
                navigation.extensionFailure
                    == "Example was removed, but some data, shortcuts or saved credentials may remain.")
            navigation.goBack()
            #expect(navigation.tab == .general)
            navigation.goForward()
            #expect(navigation.extensionPage == nil)
        }

        @Test func uninstallCollapsesRepeatedNeighborsInsideBothStacks() {
            let page = ExtensionPage(id: manifest.id)
            var history = SettingsHistory(current: .general)
            history.select(.extensions, page: page)
            history.select(.general)
            history.select(.notes)
            history.select(.extensions, page: page)
            history.select(.widgets)
            history.select(.general)
            history.select(.extensions, page: page)
            history.select(.general)
            for _ in 0..<4 { history.goBack() }

            history.removeExtension(page.id)
            #expect(history.current == .extensions)
            history.goBack()
            #expect(history.current == .notes)
            history.goBack()
            #expect(history.current == .general)
            #expect(!history.canGoBack)
            for tab in [SettingsTab.notes, .extensions, .widgets, .general] {
                history.goForward()
                #expect(history.current == tab)
            }
            #expect(!history.canGoForward)
        }

        @Test func launcherRequestAndHistoryRestoreTheSelectedCommand() throws {
            let page = ExtensionPage(id: manifest.id, command: "timer")
            let request = SettingsRequest(tab: .extensions, target: .installed(page))
            let encoded = try JSONEncoder().encode(request)
            let decoded = try JSONDecoder().decode(SettingsRequest.self, from: encoded)
            let navigation = SettingsNavigationState(tab: .general)
            navigation.select(.extensions, revealing: decoded.target)
            #expect(navigation.extensionPage == page)
            let settings = ExtensionPage(id: manifest.id, section: .preferences, command: "clock")
            navigation.select(.extensions, revealing: .installed(settings))
            navigation.select(.extensions, revealing: .installed(ExtensionPage(id: "other")))
            navigation.goBack()
            #expect(navigation.extensionPage == settings)
            #expect(navigation.scrollRequest?.target.extensionPage == settings)
            navigation.goBack()
            #expect(navigation.extensionPage == page)
            navigation.goBack()
            #expect(navigation.tab == .general)
            navigation.goForward()
            navigation.finishedUninstall(of: manifest, outcome: .success)
            #expect(navigation.extensionFailure == nil)
            #expect(navigation.extensionPage == nil)
            #expect(navigation.scrollRequest == nil)
            navigation.goForward()
            #expect(navigation.extensionPage?.id == "other")
            navigation.goBack()
            #expect(navigation.extensionPage == nil)
        }
    }
}
