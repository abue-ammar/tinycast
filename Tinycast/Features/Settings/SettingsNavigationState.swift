import Foundation
import Observation

/// Not on `AppCore`: one window's session, released in `windowWillClose` so history never survives.
@MainActor
@Observable
final class SettingsNavigationState {
    private var history: SettingsHistory
    private var requests = 0
    var importReport: BackupReport?
    var extensionFailure: String?
    var storeSearch = ExtensionStoreSearch()
    var storeScrollID: String?
    var storeFeaturedIndex = 0
    var installedQuery = "" {
        didSet { installedScrollOffset = 0 }
    }
    @ObservationIgnored var installedScrollOffset: CGFloat = 0
    var storeSelectionID: String?
    var storeRanking: [String: Int]?

    func finishedImport(_ report: BackupReport) {
        importReport = report
        guard tab == .backup else { return }
        select(.backup, revealing: .section(.backupReport))
    }

    init(tab: SettingsTab) {
        history = SettingsHistory(current: tab)
    }

    var tab: SettingsTab { history.current }
    var extensionPage: ExtensionPage? { history.extensionPage }
    var storeListingID: String? { history.storeListingID }

    var storeSection: ExtensionStoreSection { history.storeSection }

    func showStoreSection(_ section: ExtensionStoreSection) {
        switch section {
        case .discover: select(.extensionStore)
        case .installed: select(.extensions)
        case .updates, .preferences:
            history.select(.extensions, storeSection: section)
            reveal(nil)
        }
    }

    func showInstalledExtensions() {
        if history.previousIsInstalledList {
            goBack()
        } else {
            showStoreSection(.installed)
        }
    }

    func showStoreListing(id: String) {
        if tab == .extensionStore { storeSelectionID = id }
        history.select(.extensionStore, storeListingID: id)
        reveal(nil)
    }

    func finishedUninstall(of manifest: ExtensionManifest, outcome: ExtensionCall.Outcome) {
        switch outcome {
        case .success: break
        case .failure:
            extensionFailure = String(localized: "\(manifest.name) couldn't be uninstalled.")
            return
        case .cleanupFailed:
            extensionFailure = String(
                localized: """
                    \(manifest.name) was removed, but some data, shortcuts or saved credentials may remain.
                    """)
        }
        history.removeExtension(manifest.id)
        if scrollRequest?.target.extensionPage?.id == manifest.id { scrollRequest = nil }
    }

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }

    /// Set by a search result, consumed by the pane that scrolls to it.
    private(set) var scrollRequest: SettingsScrollRequest?
    /// The section lit right now. One source for the whole window, so a pane swap can't lose it.
    private(set) var flashing: SettingsTarget?

    /// A search result navigates and asks the pane to reveal one section; a sidebar row just navigates.
    func select(_ tab: SettingsTab, revealing target: SettingsTarget? = nil) {
        let preferences = tab == .extensions && target != nil && target?.extensionPage == nil
        history.select(tab, page: target?.extensionPage, storeSection: preferences ? .preferences : nil)
        // Any navigation puts the previous pulse out, so a stale light can't outlive its pane.
        reveal(target)
    }

    func beginFlash(_ target: SettingsTarget) {
        flashing = target
    }

    /// Ends the pulse, unless a later jump has already lit something else.
    func endFlash(_ target: SettingsTarget) {
        guard flashing == target else { return }
        flashing = nil
    }

    /// Released only once the pulse is over: it keys the pane's task, so clearing it early would
    /// cancel the very task doing the revealing.
    func clear(_ request: SettingsScrollRequest) {
        guard scrollRequest == request else { return }
        scrollRequest = nil
    }

    func goBack() {
        history.goBack()
        restorePage()
    }

    func goForward() {
        history.goForward()
        restorePage()
    }

    private func restorePage() {
        reveal(extensionPage.map(SettingsTarget.installed))
    }

    private func reveal(_ target: SettingsTarget?) {
        flashing = nil
        requests += 1
        scrollRequest = target.map { SettingsScrollRequest(target: $0, token: requests) }
    }
}
