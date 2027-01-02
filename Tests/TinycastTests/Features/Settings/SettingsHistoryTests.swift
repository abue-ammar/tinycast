import Foundation
import Testing

@testable import Tinycast

extension SettingsSuite {
    @MainActor
    @Suite("History")
    struct SettingsHistoryTests {
        @Test(arguments: [
            (26, 0, 0, "Accessibility", "Privacy_AllFiles"),
            (27, 0, 0, "Device Control and Data Access", "Privacy_AllFiles"),
            (27, 2, 1, "Device Control and Data Access", "Privacy_AllFiles"),
            (27, 3, 0, "System & App Protection Override", "Privacy"),
            (27, 3, 1, "System & App Protection Override", "Privacy"),
            (27, 10, 0, "System & App Protection Override", "Privacy"),
            (28, 0, 0, "System & App Protection Override", "Privacy")
        ])
        func permissionNamesAndDiskLinksFollowTheOS(
            _ major: Int, _ minor: Int, _ patch: Int, _ name: String, _ destination: String
        ) {
            let version = OperatingSystemVersion(
                majorVersion: major, minorVersion: minor, patchVersion: patch)
            let settings = PrivacySettings(version: version)
            #expect(settings.appControl.key == name)
            #expect(
                settings.diskAccessURL.absoluteString
                    == "x-apple.systempreferences:com.apple.preference.security?\(destination)")
        }

        @Test(arguments: [
            "Accessibility", "Device Control and Data Access", "System & App Protection Override"
        ])
        func appControlSearchFindsTheCurrentPermissionRow(_ query: String) throws {
            let entry = try #require(SettingsSearchCatalog.results(for: query).first)
            let anchor = SettingsAnchor.permissionsAccessibility
            #expect(entry.target == .row(anchor, anchor.title))
            #expect(entry.title == anchor.title)
            #expect(entry.breadcrumb == "Permissions › \(anchor.title)")
            if #available(macOS 27.3, *) {
                #expect(entry.title == "System & App Protection Override")
            }
        }

        @Test(arguments: ["Full Disk Access", "Доступ ко всему диску"])
        func fullDiskAccessSearchFindsBothPanes(_ query: String) {
            let targets = SettingsSearchCatalog.results(for: query).compactMap(\.target)
            let anchor = SettingsAnchor.permissionsFullDiskAccess
            #expect(targets.contains(.row(anchor, anchor.title)))
            #expect(targets.contains(.section(.fileSearchFullDiskAccess)))
        }

        @Test func onlyConfirmedControlOfAllAppsShowsGranted() {
            typealias Access = Permissions.AppControlAccess
            let denied = Access(trusted: false) {
                Issue.record("No scope check is needed without general trust")
                return true
            }
            #expect(denied == .notGranted)
            #expect(Access(trusted: true, allApps: { nil }) == .unverified)
            #expect(Access(trusted: true, allApps: { false }) == .limited)
            #expect(Access(trusted: true, allApps: { true }) == .granted)
        }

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
            #expect(SettingsTab.extensions.sidebarTab == .extensionStore)
            #expect(!grouped.contains(.extensions))
            #expect(Set(grouped) == Set(SettingsTab.allCases.map(\.sidebarTab)))
            #expect(grouped.count == Set(grouped).count)
            #expect(grouped.last == .about)
            #expect(SettingsSection.privacyAndData.tabs.last == .about)
        }

        @Test func onlyPanesThatShowExtensionsRefreshThem() {
            var expected: Set<SettingsTab> = [.widgets, .extensions, .extensionStore]
            #if DEBUG
                expected.insert(.developerMode)
            #endif
            #expect(Set(SettingsTab.allCases.filter(\.needsExtensionRefresh)) == expected)
        }

        @Test func selectablePaneIDsAreUniqueAndDistinctFromGroupIDs() {
            let sections = Set(SettingsSection.allCases.map { AnyHashable($0.id) })
            let tabs = Set(SettingsTab.allCases.map { AnyHashable($0.id) })
            #expect(sections.isDisjoint(with: tabs))
            #expect(tabs.count == SettingsTab.allCases.count)
        }

        @Test func lateImportKeepsTheReviewWithoutTakingOverAnotherPane() {
            let navigation = SettingsNavigationState(tab: .backup)
            let report = BackupReport(message: "Imported", setup: [.pane(.notes)])
            navigation.select(.notes)
            navigation.finishedImport(report)
            #expect(navigation.tab == .notes)
            #expect(navigation.scrollRequest == nil)
            navigation.goBack()
            #expect(navigation.tab == .backup)
            #expect(navigation.importReport == report)
            navigation.finishedImport(report)
            #expect(navigation.scrollRequest?.target == .section(.backupReport))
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
            ("skin tone", .emoji), ("enable emoji search", .emoji), ("mcp", .ai)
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
}
