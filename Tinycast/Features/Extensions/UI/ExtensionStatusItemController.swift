import AppKit

/// One shown menu bar command: its item, drawn from the last snapshot, and the run refreshing it.
@MainActor
final class ExtensionStatusItemController: NSObject, NSMenuDelegate {
    typealias Run = (
        _ reason: ExtensionWire.Start.Reason, _ arguments: [String: String], _ launchContext: String?
    ) -> ExtensionSession?

    private typealias Artwork = ExtensionBundle.MenuArtwork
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
    private var actionGeneration = UUID()
    private var session: ExtensionSession?
    private weak var actionSession: ExtensionSession?
    private var isOpen = false
    private var countdownTimer: Timer?
    private var artworkSources: Set<Artwork.Source> = []
    private var thumbnails: [Artwork.Source: Artwork.Thumbnail] = [:]
    private var artworkTask: Task<Void, Never>?
    private var needsArtworkRefresh = false
    private var buttonAwaitsArtwork = false
    private var menuArtwork: [(item: NSMenuItem, image: ExtensionUI.Image)] = []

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
        if let button = status.button {
            let size = NSFont.menuBarFont(ofSize: 0).pointSize
            button.font = .monospacedDigitSystemFont(ofSize: size, weight: .regular)
            button.imagePosition = .imageLeading
        }
        drawSnapshot()
    }

    isolated deinit {
        countdownTimer?.invalidate()
        artworkTask?.cancel()
    }

    func remove() {
        session = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        cancelArtworkRefresh()
        artworkSources.removeAll()
        thumbnails.removeAll()
        menuArtwork.removeAll()
        actionGeneration = UUID()
        snapshots.discardMemoryMenuBar(for: id)
        menu.cancelTracking()
        status.statusBar?.removeStatusItem(status)
    }

    func updateCountdown() {
        if snapshot?.countdown != nil { drawTitle() }
    }

    func refreshForPowerChange() {
        // A loaded menu stays alive while open. A scheduled run would otherwise coalesce into it.
        if isOpen, let session, session.state == .running, session !== actionSession,
            session.start.reason == .menuOpened || session.start.reason == .schedule,
            case .menuBar(let shown)? = session.ui, !shown.isLoading
        {
            session.stop(.closed)
        }
        refresh(.schedule)
    }

    func clearSnapshot() {
        session = nil
        actionGeneration = UUID()
        menu.cancelTracking()
        isOpen = false
        menu.removeAllItems()
        menuArtwork.removeAll()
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
        drawSnapshot()
    }

    private func restoreSnapshot() {
        snapshot = snapshots.menuBar(for: id)
        snapshotRun = nil
        drawSnapshot()
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
        refreshArtwork()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        if session?.state != .running, session?.state != .spawning { refresh(.menuOpened) }
        session?.isShown = true
    }

    /// A run still loading stops once it has loaded.
    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        if menu.items.first?.view != nil { menu.removeAllItems() }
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

    private func drawSnapshot() {
        let sources = Artwork.sources(in: snapshot)
        if sources != artworkSources {
            cancelArtworkRefresh()
            artworkSources = sources
            thumbnails = thumbnails.filter { sources.contains($0.key) }
        }
        refreshArtwork()
        drawButton()
        if isOpen, snapshot?.isHidden == true { menu.cancelTracking() }
        if isOpen { rebuildMenu() }
    }

    private func refreshArtwork() {
        guard !artworkSources.isEmpty else { return }
        if artworkTask != nil {
            needsArtworkRefresh = true
            return
        }
        artworkTask = Task { [weak self, artworkSources, bundle, thumbnails] in
            let updated = await Artwork.prepare(
                artworkSources, in: bundle, dataFolder: bundle.dataFolder, reusing: thumbnails)
            guard !Task.isCancelled, let self else { return }
            artworkTask = nil
            applyThumbnails(updated)
            if needsArtworkRefresh {
                needsArtworkRefresh = false
                refreshArtwork()
            }
        }
    }

    private func cancelArtworkRefresh() {
        artworkTask?.cancel()
        artworkTask = nil
        needsArtworkRefresh = false
    }

    private func applyThumbnails(_ updated: [Artwork.Source: Artwork.Thumbnail]) {
        let previous = thumbnails
        thumbnails = updated
        func changed(_ image: ExtensionUI.Image?) -> Bool {
            guard let source = Artwork.Source(image) else { return false }
            return previous[source]?.image !== updated[source]?.image
        }
        if buttonAwaitsArtwork || changed(snapshot?.image) { drawButton() }
        for (item, image) in menuArtwork where changed(image) {
            item.image = menuImage(image)
        }
    }

    private func menuImage(_ image: ExtensionUI.Image) -> NSImage? {
        let thumbnail = Artwork.Source(image).flatMap { thumbnails[$0]?.image }
        return ExtensionBundle.nsImage(image, side: Self.imageSide, thumbnail: thumbnail)
    }

    private func drawButton() {
        status.isVisible = snapshot?.isHidden != true
        guard let button = status.button else { return }
        let source = Artwork.Source(snapshot?.image)
        buttonAwaitsArtwork = artworkTask != nil && source.map { thumbnails[$0] == nil } == true
        if !buttonAwaitsArtwork { button.image = snapshot?.image.flatMap(menuImage) }
        button.toolTip = snapshot?.tooltip
        button.setAccessibilityLabel(snapshot?.title ?? title)
        drawTitle()
    }

    private func drawTitle() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        guard let button = status.button else { return }
        let fallback = snapshot?.title ?? (button.image == nil && !buttonAwaitsArtwork ? title : "")
        let now = Date.now
        guard status.isVisible, let countdown = snapshot?.countdown, let at = countdownDate(countdown),
            at > now
        else {
            button.title = fallback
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
        button.title = text
        button.setAccessibilityValue(
            duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        let next = at - (seconds - precision)
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.drawTitle() }
        }
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        menuArtwork.removeAll(keepingCapacity: true)
        guard let snapshot, !snapshot.isLoading || !snapshot.sections.isEmpty else {
            let loading = NSMenuItem()
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.sizeToFit()
            spinner.setAccessibilityLabel(String(localized: "Loading…"))
            let view = NSView(
                frame: NSRect(x: 0, y: 0, width: Theme.Size.menuWidth, height: Theme.Size.barButtonHeight))
            spinner.setFrameOrigin(
                NSPoint(
                    x: view.bounds.midX - spinner.frame.width / 2,
                    y: view.bounds.midY - spinner.frame.height / 2))
            view.addSubview(spinner)
            spinner.startAnimation(nil)
            loading.view = view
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
        if let image {
            menuItem.image = menuImage(image)
            if Artwork.Source(image) != nil { menuArtwork.append((menuItem, image)) }
        }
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
