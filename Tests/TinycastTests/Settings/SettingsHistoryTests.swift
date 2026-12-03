import Foundation
import Testing

@testable import Tinycast

@MainActor
struct SettingsHistoryTests {
    @Test func selectingAPaneLeavesTheInitialPaneBehind() {
        var history = SettingsHistory(current: .general)
        #expect(!history.canGoBack)
        #expect(!history.canGoForward)

        history.select(.clipboard)
        #expect(history.current == .clipboard)
        #expect(history.canGoBack)
        #expect(!history.canGoForward)
    }

    @Test func selectingTheSamePaneNeverAddsAStop() {
        var history = SettingsHistory(current: .general)
        history.select(.general)
        #expect(!history.canGoBack)

        history.select(.backup)
        history.select(.backup)
        history.goBack()
        #expect(history.current == .general)
    }

    @Test func backAndForwardWalkTheSameEntries() {
        var history = SettingsHistory(current: .general)
        history.select(.snippets)
        history.select(.emoji)

        history.goBack()
        #expect(history.current == .snippets)
        #expect(history.canGoForward)
        history.goBack()
        #expect(history.current == .general)

        history.goForward()
        history.goForward()
        #expect(history.current == .emoji)
        #expect(!history.canGoForward)
    }

    @Test func selectingAfterGoingBackReplacesTheForwardPath() {
        var history = SettingsHistory(current: .general)
        history.select(.snippets)
        history.select(.emoji)
        history.goBack()
        history.goBack()

        history.select(.about)
        #expect(history.current == .about)
        #expect(!history.canGoForward)
        history.goBack()
        #expect(history.current == .general)
    }

    @Test func navigationStopsAtTheEndsOfHistory() {
        var history = SettingsHistory(current: .general)
        history.goBack()
        #expect(history.current == .general)
        history.goForward()
        #expect(history.current == .general)

        history.select(.about)
        history.goForward()
        #expect(history.current == .about)
    }

    @Test func everyPaneAppearsOnceInTheSidebar() {
        let grouped = SettingsSection.allCases.flatMap(\.tabs)
        #expect(Set(grouped) == Set(SettingsTab.allCases))
        #expect(grouped.count == SettingsTab.allCases.count)
    }

    @Test func selectablePaneIDsAreUniqueAndDistinctFromGroupIDs() {
        let sections = Set(SettingsSection.allCases.map { AnyHashable($0.id) })
        let tabs = Set(SettingsTab.allCases.map { AnyHashable($0.id) })
        #expect(sections.isDisjoint(with: tabs))
        #expect(tabs.count == SettingsTab.allCases.count)
    }

    @Test func theSearchCatalogCoversEveryPane() {
        #expect(Set(SettingsSearchCatalog.entries.map(\.tab)) == Set(SettingsTab.allCases))
    }

    @Test func searchResultsHaveUniqueIdentities() {
        let ids = SettingsSearchCatalog.entries.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test(arguments: [
        ("hyper", SettingsTab.general), ("caps lock", .general), ("launch at login", .general),
        ("automatically check for updates", .general), ("popup", .general),
        ("paste history", .clipboard), ("window manage", .windowManagement),
        ("skin tone", .emoji), ("mcp", .ai)
    ])
    func knownSearchTermsFindTheirPaneFirst(_ query: String, _ tab: SettingsTab) throws {
        let first = try #require(SettingsSearchCatalog.results(for: query).first)
        #expect(first.tab == tab)
    }

    @Test func catalogAnchorsBelongToThePaneThatOffersThem() {
        let misplaced = SettingsSearchCatalog.entries.filter { entry in
            entry.anchor.map { $0.tab != entry.tab } ?? false
        }
        #expect(misplaced.map(\.id).isEmpty)
    }

    @Test func eachPaneHasOneTopLevelSearchResult() {
        let panes = SettingsSearchCatalog.entries.filter { $0.anchor == nil }.map(\.tab)
        #expect(Set(panes).count == panes.count)
    }

    @Test func matchingAPaneTitleOutranksMatchingABreadcrumb() throws {
        let first = try #require(SettingsSearchCatalog.results(for: "extensions").first)
        #expect(first.tab == .extensions)
    }

    @Test func searchReturnsNothingForAnUnmatchedQuery() {
        #expect(SettingsSearchCatalog.results(for: "nothing here matches at all").isEmpty)
    }

    @Test func plainPaneSelectionDoesNotRequestScroll() {
        let navigation = SettingsNavigationState(tab: .general)
        #expect(navigation.scrollRequest == nil)
        navigation.select(.clipboard)
        #expect(navigation.scrollRequest == nil)
    }

    @Test func revealingTheSameSectionTwiceMakesTwoRequests() throws {
        let navigation = SettingsNavigationState(tab: .general)
        navigation.select(.clipboard)
        navigation.select(.general, revealing: .section(.generalHyperKey))
        let first = try #require(navigation.scrollRequest)
        #expect(first.target == .section(.generalHyperKey))
        #expect(navigation.tab == .general)

        navigation.select(.general, revealing: .section(.generalHyperKey))
        let second = try #require(navigation.scrollRequest)
        #expect(first != second)
        navigation.clear(first)
        #expect(navigation.scrollRequest == second)
        navigation.clear(second)
        #expect(navigation.scrollRequest == nil)
    }

    @Test func aFlashBelongsToItsTargetAndEndsOnNavigation() {
        let navigation = SettingsNavigationState(tab: .general)
        navigation.select(.clipboard, revealing: .row(.clipboardHistory, "Keep history for"))
        navigation.beginFlash(.row(.clipboardHistory, "Keep history for"))
        #expect(navigation.flashing == .row(.clipboardHistory, "Keep history for"))

        navigation.endFlash(.section(.generalHyperKey))
        #expect(navigation.flashing != nil)
        navigation.endFlash(.row(.clipboardHistory, "Keep history for"))
        #expect(navigation.flashing == nil)

        navigation.beginFlash(.row(.clipboardHistory, "Keep history for"))
        navigation.select(.general)
        #expect(navigation.flashing == nil)
    }
}
