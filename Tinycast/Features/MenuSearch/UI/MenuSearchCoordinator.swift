import AppKit

@MainActor
final class MenuSearchCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let session: MenuSearchSession
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    /// The app the open snapshot belongs to; activation re-resolves against this, never a retarget.
    private var frozenApp: NSRunningApplication?
    /// One decode shared by every row; resolved once per show so the list never re-hits icons.
    private(set) var frozenIconURL: URL?
    private(set) var frozenIconStamp: Int = 0

    init(
        settings: AppSettings, appIndex: AppIndex, session: MenuSearchSession,
        palette: PaletteState, paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.session = session
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible([.searchMenuItems], settings.navigationEnabled)
        guard !settings.navigationEnabled else { return }
        session.reset()
        if palette.mode == .menuSearch { palette.prepare(mode: .launcher) }
    }

    private func target(for app: NSRunningApplication?) -> MenuSearchTarget {
        MenuSearchTarget.classify(
            appName: app?.localizedName,
            isSelf: app?.bundleIdentifier == Bundle.main.bundleIdentifier,
            hasMenuBar: app?.activationPolicy == .regular,
            isExcluded: app?.bundleIdentifier
                .map(settings.menuSearchDisabledApps.contains) ?? false)
    }

    func show(query: String = "") {
        guard settings.navigationEnabled else { return }
        let app = paletteCoordinator.targetApp
        if case .searchable = target(for: app), let app, !Permissions.canControl(app, prompt: true) {
            Task { await self.reportPermissionFailure() }
            return
        }
        paletteCoordinator.togglePalette(mode: .menuSearch, seeding: query.isEmpty ? nil : query)
    }

    /// Every open walks anew, a restore included: hiding dropped the last snapshot.
    func load() {
        let app = paletteCoordinator.targetApp
        frozenApp = app
        if let url = app?.bundleURL {
            frozenIconURL = url
            frozenIconStamp = FileIconStamp.value(for: url)
        } else {
            frozenIconURL = nil
            frozenIconStamp = 0
        }
        let target = target(for: app)
        switch target {
        case .searchable:
            if let app {
                guard Permissions.canControl(app) else {
                    session.present(target: target, snapshot: [])
                    return
                }
                session.startWalk(
                    target: target, pid: app.processIdentifier,
                    showsAppleMenu: settings.menuSearchShowsAppleMenu
                ) { Permissions.canControl(app) }
            } else {
                session.present(target: .noApplication, snapshot: [])
            }
        case .excluded, .selfTarget, .menuLess, .noApplication:
            session.present(target: target, snapshot: [])
        }
    }

    func activate(_ item: MenuSearchItem) {
        guard let app = frozenApp, !app.isTerminated else {
            Task { await self.reportGone(targetName: session.targetName) }
            return
        }
        guard case .searchable = target(for: app) else { return }
        guard Permissions.canControl(app) else {
            Task { await self.reportPermissionFailure() }
            return
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        app.activate()
        let application = AXMenuAccess.application(for: app.processIdentifier)
        guard
            let leaf = AXMenuAccess.resolveLeaf(
                in: application, path: item.parentComponents, title: item.title),
            AXMenuAccess.isActionable(leaf),
            Permissions.canControl(app), AXMenuAccess.press(leaf)
        else {
            Task { await self.reportPressFailure(item: item) }
            return
        }
    }

    // MARK: - Reporting

    private func reportPermissionFailure() async {
        let openSettings = await core.reportFailure(
            title: Permissions.appControlRequired,
            message: String(localized: "Searching menus reads the front app's menu bar."),
            symbol: "menubar.rectangle", recovery: String(localized: "Open Settings"))
        if openSettings { Permissions.openAccessibilitySettings() }
    }

    private func reportGone(targetName: String?) async {
        await core.showNotice(
            title: String(localized: "Couldn't Activate Menu Item"),
            message: targetName.map { String(localized: "\($0) is no longer running.") }
                ?? String(localized: "The application is no longer running."),
            symbol: "menubar.rectangle", tone: .danger)
    }

    private func reportPressFailure(item: MenuSearchItem) async {
        await core.showNotice(
            title: String(localized: "Couldn't Activate “\(item.title)”"),
            message: String(localized: "Its menu changed before the press landed. Search again and retry."),
            symbol: "menubar.rectangle", tone: .danger)
    }
}
