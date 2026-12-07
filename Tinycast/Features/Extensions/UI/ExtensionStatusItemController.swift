import AppKit

/// One shown menu bar command: its item, drawn from the last snapshot, and the run refreshing it.
@MainActor
final class ExtensionStatusItemController: NSObject, NSMenuDelegate {
    typealias Run = (
        _ reason: ExtensionWire.Start.Reason, _ arguments: [String: String], _ launchContext: String?
    ) -> ExtensionSession?

    private static let imageSide: CGFloat = 16

    private struct Action {
        let id: String
        let generation: UUID
        let run: ObjectIdentifier?
    }

    private let id: ExtensionCommandID
    private let title: String
    let bundle: ExtensionBundle
    private let snapshots: ExtensionSnapshotStore
    private let countdownDate: (ExtensionUI.MenuBar.Countdown) -> Date?
    private let run: Run
    private let status: NSStatusItem
    private let menu = NSMenu()
    private var snapshot: ExtensionUI.MenuBar?
    private var snapshotRun: ObjectIdentifier?
    private var icon: NSImage?
    private var actionGeneration = UUID()
    /// Until its run ends.
    private var session: ExtensionSession?
    private weak var actionSession: ExtensionSession?
    private var isOpen = false
    private var countdownTimer: Timer?

    init(
        id: ExtensionCommandID, title: String, bundle: ExtensionBundle, snapshots: ExtensionSnapshotStore,
        status: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength),
        countdownDate: @escaping (ExtensionUI.MenuBar.Countdown) -> Date? = { _ in nil },
        run: @escaping Run
    ) {
        self.id = id
        self.title = title
        self.bundle = bundle
        self.snapshots = snapshots
        self.status = status
        self.countdownDate = countdownDate
        self.run = run
        snapshot = snapshots.menuBar(for: id)
        super.init()
        status.autosaveName = id.entryID
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
        drawButton()
    }

    isolated deinit {
        countdownTimer?.invalidate()
    }

    func remove() {
        session = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        actionGeneration = UUID()
        snapshots.discardMemoryMenuBar(for: id)
        menu.cancelTracking()
        status.statusBar?.removeStatusItem(status)
    }

    func updateCountdown() {
        if snapshot?.countdown != nil { drawTitle() }
    }

    func clearSnapshot() {
        session = nil
        actionGeneration = UUID()
        menu.cancelTracking()
        isOpen = false
        menu.removeAllItems()
        restoreSnapshot()
    }

    /// False when the manager refuses the run, which leaves the current one in place.
    @discardableResult
    func refresh(
        _ reason: ExtensionWire.Start.Reason, arguments: [String: String] = [:], launchContext: String? = nil
    ) -> Bool {
        guard let started = run(reason, arguments, launchContext), started.state != .gone else {
            return false
        }
        follow(started)
        return true
    }

    /// Its renders draw the item, and it stops once its menu is closed and it isn't loading.
    private func follow(_ started: ExtensionSession) {
        if snapshotRun != nil { restoreSnapshot() }
        session = started
        started.isShown = isOpen
        let defaults =
            bundle.manifest.commands.first { $0.name == id.command }?.suppliedArguments(in: [:]) ?? [:]
        let transient = (started.start.arguments ?? [:]) != defaults || started.start.launchContext != nil
        started.onUIChange = { [weak self, weak started] _ in
            guard let self, let started, session === started else { return }
            if started.state == .gone {
                session = nil
                if snapshotRun != nil { restoreSnapshot() }
                return
            }
            guard case .menuBar(let snapshot)? = started.ui else { return }
            show(snapshot, transientRun: transient ? ObjectIdentifier(started) : nil)
            if !isOpen, !snapshot.isLoading {
                started.stop(.closed, finishingMenuAction: actionSession === started)
            }
        }
    }

    /// Drawn again even when equal, since a data file it names may have changed.
    private func show(_ incoming: ExtensionUI.MenuBar, transientRun: ObjectIdentifier?) {
        let visible = transientRun == nil ? snapshots.setMenuBar(incoming, for: id) : incoming
        if incoming.isLoading, visible == snapshot, transientRun == snapshotRun { return }
        snapshot = visible
        snapshotRun = transientRun
        drawButton()
        if isOpen { rebuildMenu() }
    }

    private func restoreSnapshot() {
        snapshot = snapshots.menuBar(for: id)
        snapshotRun = nil
        drawButton()
        if isOpen { rebuildMenu() }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        if session?.state != .running, session?.state != .spawning { refresh(.menuOpened) }
        session?.isShown = true
    }

    /// A run still loading stops once it has loaded.
    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        guard let session else { return }
        session.isShown = false
        if case .menuBar(let shown)? = session.ui, !shown.isLoading {
            session.stop(.closed, finishingMenuAction: actionSession === session)
        }
    }

    /// AppKit sends it after the menu has closed, when a run that had loaded is already stopping.
    @objc private func choose(_ item: NSMenuItem) {
        guard let action = item.representedObject as? Action, action.generation == actionGeneration else {
            return
        }
        let isRightClick = NSApp.currentEvent?.type == .rightMouseUp
        let input: ExtensionWire.Input = isRightClick ? .rightClick(action: action.id) : .action(action.id)
        let selected: ExtensionSession
        if let session, session.state == .spawning || session.state == .running,
            session.start.reason == .user || session.start.reason == .menuOpened,
            action.run == nil || action.run == ObjectIdentifier(session)
        {
            selected = session
        } else {
            guard action.run == nil, let started = run(.user, [:], nil), started.state != .gone else {
                return
            }
            follow(started)
            selected = started
        }
        actionSession = selected
        selected.send(input)
    }

    // MARK: - Drawing

    private func drawButton() {
        status.isVisible = snapshot?.isHidden != true
        guard let button = status.button else { return }
        icon = snapshot?.image.flatMap { bundle.nsImage($0, side: Self.imageSide) }
        button.imagePosition = .imageLeading
        button.toolTip = snapshot?.tooltip
        button.setAccessibilityLabel(snapshot?.title ?? title)
        drawTitle(updateIcon: true)
    }

    private func drawTitle(updateIcon: Bool = false) {
        countdownTimer?.invalidate()
        countdownTimer = nil
        guard let button = status.button else { return }
        let fallback = snapshot?.title ?? (icon == nil ? title : "")
        let now = Date.now
        guard status.isVisible, let countdown = snapshot?.countdown, let at = countdownDate(countdown),
            at > now
        else {
            drawLabel(fallback, on: button, updateIcon: updateIcon)
            button.setAccessibilityValue(nil)
            return
        }
        let precision: Double = countdown.precision == .minute ? 60 : 1
        let seconds = ceil(at.timeIntervalSince(now) / precision) * precision
        let duration = Duration.seconds(seconds)
        let pattern: Duration.TimeFormatStyle.Pattern =
            switch (countdown.precision, seconds) {
            case (.minute, _): .hourMinute(padHourToLength: 2)
            case (.second, 3_600...): .hourMinuteSecond(padHourToLength: 2)
            case (.second, _): .minuteSecond(padMinuteToLength: 2)
            }
        let text = duration.formatted(.time(pattern: pattern))
        drawLabel(text, on: button, updateIcon: updateIcon)
        button.setAccessibilityValue(
            duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        let next = at - (seconds - precision)
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.drawTitle() }
        }
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
    }

    private func drawLabel(_ text: String, on button: NSStatusBarButton, updateIcon: Bool) {
        if updateIcon || text.isEmpty != button.title.isEmpty {
            button.image = text.isEmpty ? icon : icon.map { Self.alignedIcon($0, in: button) }
        }
        if button.title != text { button.title = text }
    }

    private static func alignedIcon(_ icon: NSImage, in button: NSStatusBarButton) -> NSImage {
        let font = button.font ?? NSFont.menuBarFont(ofSize: 0)
        let configuration = NSImage.SymbolConfiguration(
            pointSize: font.pointSize, weight: .regular, scale: .medium)
        let source = icon.withSymbolConfiguration(configuration) ?? icon
        let gap = Theme.Spacing.xxs
        let bottomInset = Theme.Spacing.xxs
        let size = source.size
        let leftInset = button.userInterfaceLayoutDirection == .rightToLeft ? gap : 0
        let image = NSImage(
            size: .init(width: size.width + gap, height: size.height + bottomInset), flipped: false
        ) { rect in
            source.draw(
                in: .init(
                    x: rect.minX + leftInset, y: rect.minY + bottomInset,
                    width: size.width, height: size.height))
            return true
        }
        image.isTemplate = icon.isTemplate
        return image
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        guard let snapshot else {
            let loading = NSMenuItem(title: String(localized: "Loading…"), action: nil, keyEquivalent: "")
            loading.isEnabled = false
            return menu.addItem(loading)
        }
        add(snapshot.sections, to: menu)
    }

    private func add(_ sections: [ExtensionUI.MenuBar.Section], to menu: NSMenu) {
        for (index, section) in sections.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            if let title = section.title { menu.addItem(.sectionHeader(title: title)) }
            for item in section.items { add(item, to: menu) }
        }
    }

    private func add(_ item: ExtensionUI.MenuBar.Item, to menu: NSMenu) {
        let menuItem = menuItem(item.title, subtitle: item.subtitle, image: item.image)
        menuItem.toolTip = item.tooltip
        menu.addItem(menuItem)
        switch item.kind {
        case .label:
            menuItem.isEnabled = false
        case .submenu(let sections):
            let submenu = NSMenu(title: item.title)
            submenu.autoenablesItems = false
            add(sections, to: submenu)
            menuItem.submenu = submenu
        case .action(let id, let shortcut, let alternate, let isChecked):
            choosing(menuItem, sends: id, shortcut: shortcut)
            menuItem.state = isChecked ? .on : .off
            guard let alternate, !menuItem.keyEquivalentModifierMask.contains(.option) else { return }
            let alternateItem = self.menuItem(
                alternate.title, subtitle: alternate.subtitle, image: alternate.image)
            choosing(alternateItem, sends: alternate.id, shortcut: shortcut)
            alternateItem.keyEquivalentModifierMask = menuItem.keyEquivalentModifierMask.union(.option)
            alternateItem.isAlternate = true
            menu.addItem(alternateItem)
        }
    }

    private func menuItem(_ title: String, subtitle: String?, image: ExtensionUI.Image?) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.subtitle = subtitle
        menuItem.image = image.flatMap { bundle.nsImage($0, side: Self.imageSide) }
        // The extension chose the image, so it shows even where macOS 27 hides menu images.
        if #available(macOS 27, *) { menuItem.preferredImageVisibility = .visible }
        return menuItem
    }

    private func choosing(_ menuItem: NSMenuItem, sends action: String, shortcut: ExtensionUI.Shortcut?) {
        menuItem.target = self
        menuItem.action = #selector(choose(_:))
        menuItem.representedObject = Action(id: action, generation: actionGeneration, run: snapshotRun)
        guard let shortcut, let key = shortcut.keyEquivalent else { return }
        menuItem.keyEquivalent = key
        menuItem.keyEquivalentModifierMask = shortcut.modifierMask
    }
}
