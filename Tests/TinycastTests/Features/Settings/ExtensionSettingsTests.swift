import Foundation
import SwiftUI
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

        @Test func storeHistoryReturnsToTheSameSearchAndListingAfterConfigure() {
            let navigation = SettingsNavigationState(tab: .extensionStore)
            navigation.storeSearch.query = "timer"
            navigation.storeSearch.category = "productivity"
            navigation.storeSearch.author = manifest.author.github
            navigation.storeSearch.order = .recentlyAdded
            navigation.storeScrollID = manifest.id
            let search = navigation.storeSearch
            navigation.showStoreListing(id: manifest.id)
            navigation.showStoreListing(id: manifest.id)
            let page = ExtensionPage(id: manifest.id)
            navigation.select(.extensions, revealing: .installed(page))
            navigation.goBack()
            #expect(navigation.tab == .extensionStore)
            #expect(navigation.storeListingID == manifest.id)
            #expect(navigation.scrollRequest == nil)
            navigation.goBack()
            #expect(navigation.tab == .extensionStore)
            #expect(navigation.storeListingID == nil)
            #expect(navigation.storeSearch == search)
            #expect(navigation.storeScrollID == manifest.id)
            #expect(navigation.storeSelectionID == manifest.id)
            navigation.goForward()
            #expect(navigation.storeListingID == manifest.id)
            navigation.goForward()
            #expect(navigation.scrollRequest?.target == .installed(page))
            navigation.finishedUninstall(of: manifest, outcome: .success)
            navigation.goBack()
            #expect(navigation.storeListingID == manifest.id)
        }

        @Test func sidebarSearchDistinguishesStoreFromUpdates() throws {
            let store = try #require(SettingsSearchCatalog.results(for: "extension store").first)
            #expect(store.tab == .extensionStore)
            #expect(store.target == nil)
            let updates = try #require(
                SettingsSearchCatalog.results(for: "update extensions automatically").first)
            #expect(updates.anchor == .extensionsUpdates)
        }

        @Test func backFromManagementPreservesInstalledSearchAndForwardHistory() {
            let navigation = SettingsNavigationState(tab: .extensionStore)
            navigation.showStoreSection(.installed)
            navigation.installedQuery = "Sample"
            navigation.installedScrollOffset = 2876
            let page = ExtensionPage(id: "sample-50")
            navigation.select(.extensions, revealing: .installed(page))
            navigation.goBack()
            #expect(navigation.storeSection == .installed)
            #expect(navigation.extensionPage == nil)
            #expect(navigation.installedQuery == "Sample")
            #expect(navigation.installedScrollOffset == 2876)
            navigation.installedQuery = "Timer"
            #expect(navigation.installedScrollOffset == 0)
            navigation.goForward()
            #expect(navigation.extensionPage == page)
            navigation.goBack()
            navigation.goBack()
            #expect(navigation.storeSection == .discover)
        }

        @Test func unavailableExtensionCanReturnToInstalledFromAListing() {
            let navigation = SettingsNavigationState(tab: .extensionStore)
            navigation.storeFeaturedIndex = 4
            navigation.showStoreListing(id: manifest.id)
            navigation.select(.extensions, revealing: .installed(.init(id: manifest.id)))
            navigation.showInstalledExtensions()
            #expect(navigation.storeSection == .installed)
            #expect(navigation.extensionPage == nil)
            #expect(navigation.storeFeaturedIndex == 4)
            navigation.select(.extensions, revealing: .installed(.init(id: manifest.id)))
            navigation.showInstalledExtensions()
            #expect(navigation.extensionPage == nil)
            #expect(navigation.canGoForward)
        }

        @Test func installedSearchIncludesCommandsAndAuthorHandles() throws {
            let scratch = try ScratchDirectory()
            let item = ExtensionLibrary.Item(
                bundle: .init(
                    url: scratch.url, location: scratch.url, manifest: manifest, origin: .store, iconStamp: 0),
                record: ExtensionRecord())
            for query in ["", "example", "CLOCK", "auth", "@Author"] {
                #expect(item.matches(query))
            }
            #expect(!item.matches("notes"))
            #expect(!ExtensionStoreSearch.matches(manifest.author, query: "example"))
        }

        @Test func storeFitsTheNarrowSettingsPaneWithAndWithoutFilters() {
            let size = CGSize(
                width: Theme.Size.settingsDetailMinimum, height: Theme.Size.settingsWindow.height)
            for (count, featuredCount) in [(1, 1), (3, 1), (6, 6)] {
                let entries = (0..<count).map {
                    StoreFixture.entry(
                        "sample-\($0)", name: "Example with a particularly long extension title")
                }
                let browser = ExtensionStoreBrowser(
                    index: StoreFixture.index(entries, featured: entries.prefix(featuredCount).map(\.id)),
                    counts: ["sample-0": 100_000],
                    badge: { $0 == "sample-1" ? "Waiting for the command to finish…" : nil }
                ) { entry in
                    Text(verbatim: entry.name).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .environment(SettingsNavigationState(tab: .extensionStore))
                .environment(\.locale, Locale(identifier: "de"))
                let host = NSHostingController(rootView: browser)
                let fitted = host.sizeThatFits(in: size)
                #expect(fitted.width <= size.width)
                #expect(fitted.height > 0 && fitted.height <= size.height)
            }
        }

        @Test func storeNavigationRestoresSectionsAndSearchRevealsPreferences() {
            let navigation = SettingsNavigationState(tab: .extensionStore)
            navigation.storeSearch.query = "timer"
            navigation.showStoreSection(.installed)
            navigation.showStoreSection(.updates)
            navigation.showStoreListing(id: "sample")
            #expect(navigation.storeListingID == "sample")
            navigation.goBack()
            #expect(navigation.storeSection == .updates)
            navigation.goBack()
            #expect(navigation.storeSection == .installed)
            navigation.goBack()
            #expect(navigation.storeSection == .discover)
            #expect(navigation.storeSearch.query == "timer")
            navigation.select(.extensions, revealing: .section(.extensionsCommands))
            #expect(navigation.storeSection == .preferences)
            #expect(navigation.scrollRequest?.target == .section(.extensionsCommands))
            navigation.select(.extensions, revealing: .installed(ExtensionPage(id: "sample")))
            #expect(navigation.storeSection == .installed)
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
