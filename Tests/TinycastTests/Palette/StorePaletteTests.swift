import Testing

@testable import Tinycast

extension PaletteSuite {
    @MainActor
    @Suite("Extension Store")
    struct StorePaletteTests {
        @Test func rootSearchFindsTheStoreUnderExtensions() throws {
            let entry = try #require(CommandCatalog.entry(for: .extensionStore))
            #expect(entry.kind == .command)
            #expect(entry.settingsOwner == .extensions)
            #expect(entry.alternateTitles.contains("Extension Store"))
            #expect(CommandCatalog.entries(ownedBy: .extensions).contains { $0.id == entry.id })
            #expect(!DeepLinkConsentPolicy.requiresConsent(.command(.extensionStore)))
        }

        @Test func backRestoresTheListingAndTheFilteredResultsAfterAnExtensionRuns() {
            let state = PaletteState()
            state.query = "store"
            state.push(mode: .extensionStore)
            state.store.search.category = "productivity"
            state.store.search.order = .recentlyAdded
            state.query = "sleep blockers"
            state.selection = 2
            state.storeTopID = "clock"
            state.openStoreListing(id: "coffee", matchedCommand: "show-blockers")
            #expect(state.mode == .storeDetails)
            #expect(state.store.tab == .commands)
            #expect(state.query.isEmpty)

            state.push(mode: .extensionCommand)
            #expect(state.canReturnToStore)
            #expect(state.pop())
            #expect(state.mode == .storeDetails)
            #expect(state.store.id == "coffee")
            #expect(state.store.matchedCommand == "show-blockers")
            #expect(state.pop())
            #expect(state.mode == .extensionStore)
            #expect(state.query == "sleep blockers")
            #expect(state.store.search.category == "productivity")
            #expect(state.store.search.order == .recentlyAdded)
            #expect(state.restoredSelection == 2)
            #expect(state.store.topID == "clock")
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "store")
            state.push(mode: .extensionCommand)
            #expect(!state.canReturnToStore)
        }

        @Test func aRefreshFollowsTheSelectedIDAndClampsADeletedRow() {
            let updated = ["coffee", "notes"]
            #expect(StorePaletteState.selection(of: "coffee", in: updated, fallback: 2) == 0)
            #expect(StorePaletteState.selection(of: "removed", in: updated, fallback: 2) == 1)
            #expect(StorePaletteState.selection(of: "removed", in: [], fallback: 2) == 0)
        }

        @Test func detailTabsWrapAndSkipAbsentCommands() {
            #expect(StoreDetailTab.overview.next(backwards: false, hasCommands: true) == .commands)
            #expect(StoreDetailTab.overview.next(backwards: false, hasCommands: false) == .history)
            #expect(StoreDetailTab.overview.next(backwards: true, hasCommands: true) == .history)
            #expect(StoreDetailTab.history.next(backwards: false, hasCommands: true) == .overview)
        }

        @Test func previewArrowsStayInOneBackStepAndIgnoreMissingMedia() {
            let state = PaletteState()
            state.prepare(mode: .extensionStore)
            state.openStoreListing(id: "fixture", matchedCommand: nil)
            state.moveStorePreview(by: 1, count: 0)
            #expect(state.mode == .storeDetails)
            state.moveStorePreview(by: 1, count: 2)
            #expect(state.mode == .storePreview)
            #expect(state.store.preview == 0)
            state.moveStorePreview(by: 1, count: 2)
            state.moveStorePreview(by: 1, count: 2)
            #expect(state.store.preview == 1)
            state.moveStorePreview(by: -1, count: 2)
            #expect(state.store.preview == 0)
            #expect(state.pop())
            #expect(state.mode == .storeDetails)
            #expect(state.store.preview == nil)
            state.showStorePreview(1)
            state.showStorePreview(nil)
            #expect(state.mode == .storeDetails)
            #expect(state.pop())
            #expect(state.mode == .extensionStore)
        }

        @Test func singleListingStillOffersItsCategoriesAndDiscoveryViews() {
            let state = PaletteState()
            let index = StoreFixture.index([StoreFixture.entry("coffee")])
            let picker = StorePaletteFilter(vm: state, index: index, counts: ["coffee": 7])
            #expect(picker.isVisible)
            #expect(picker.title == "All Categories")
            #expect(picker.menu.items.compactMap(\.sectionTitle) == ["Browse", "Categories", "Author"])
            picker.menu.items.first { $0.title == "Most Popular" }?.action()
            #expect(state.store.ranking == ["coffee": 7])
            #expect(picker.title == "Most Popular")
            picker.menu.items.first { $0.title == "Coffee" }?.action()
            #expect(state.store.search.category == "coffee")
            #expect(picker.menu.items[picker.selection].title == "Coffee")
            #expect(picker.badge == 2)
            picker.menu.items.last?.action()
            #expect(state.store.search.author == "alex")
            #expect(state.store.search.category == nil)
            #expect(picker.menu.items[picker.selection].detail == "@alex")
            #expect(state.store.search.order == .popular)
            picker.menu.items.first { $0.title == "All Categories" }?.action()
            #expect(picker.title == "Most Popular")
            #expect(picker.badge == nil)
            picker.menu.items.first?.action()
            #expect(state.store.ranking == nil)
            #expect(state.store.search == ExtensionStoreSearch())
            #expect(
                ExtensionStoreSearch.Order.available(counts: [:]) == [
                    .name, .featured, .recentlyAdded, .recentlyUpdated
                ])
            #expect(ExtensionStoreSearch.Order.available(counts: ["coffee": 1]).contains(.popular))
        }

        @Test func theCommandMenuPrioritizesAMatchOnlyIfInstalled() {
            let commands = [
                ExtensionManifest.Command(name: "start", title: "Start", mode: .noView),
                ExtensionManifest.Command(name: "show", title: "Show Blockers", mode: .view),
                ExtensionManifest.Command(name: "stop", title: "Stop", mode: .noView)
            ]
            let ordered = ExtensionStoreSearch.orderedCommands(commands, matching: "show")
            #expect(ordered.map(\.name) == ["show", "start", "stop"])
            #expect(ExtensionStoreSearch.orderedCommands(commands, matching: "new-command") == commands)
        }
    }
}
