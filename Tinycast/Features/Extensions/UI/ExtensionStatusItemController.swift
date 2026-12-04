import AppKit

/// One shown menu bar command: its item, drawn from the last snapshot, and the run refreshing it.
@MainActor
final class ExtensionStatusItemController: NSObject, NSMenuDelegate {
    typealias Run = (ExtensionWire.Start.Reason) -> ExtensionSession?

    private let title: String
    private let assets: URL
    private let run: Run
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var snapshot: ExtensionUI.MenuBar?
    /// Until its run ends; an action goes to it.
    private var session: ExtensionSession?
    private var isOpen = false

    init(id: ExtensionCommandID, title: String, assets: URL, run: @escaping Run) {
        self.title = title
        self.assets = assets
        self.run = run
        super.init()
        status.autosaveName = id.entryID
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
        drawButton()
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    /// A run the manager refuses leaves the current one in place.
    func refresh(_ reason: ExtensionWire.Start.Reason) {
        guard let started = run(reason) else { return }
        session = started
        started.isShown = isOpen
        started.onUIChange = { [weak self, weak started] _ in
            guard let self, let started, session === started else { return }
            if started.state == .gone { return session = nil }
            if case .menuBar(let snapshot)? = started.ui { show(snapshot) }
        }
    }

    private func show(_ snapshot: ExtensionUI.MenuBar) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        drawButton()
        if isOpen { rebuildMenu() }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        if session == nil { refresh(.menuOpened) }
        session?.isShown = true
    }

    /// AppKit sends a chosen item's action after this, so the run is left to the idle delay.
    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        session?.isShown = false
    }

    // MARK: - Drawing

    private func drawButton() {
        guard let button = status.button else { return }
        let image = snapshot?.image.flatMap { nsImage($0, side: 18) }
        button.image = image
        button.imagePosition = .imageLeading
        button.title = snapshot?.title ?? (image == nil ? title : "")
        button.setAccessibilityLabel(snapshot?.title ?? title)
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        guard let snapshot else {
            let loading = NSMenuItem(title: String(localized: "Loading…"), action: nil, keyEquivalent: "")
            loading.isEnabled = false
            return menu.addItem(loading)
        }
        for (index, section) in snapshot.sections.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            if let title = section.title { menu.addItem(.sectionHeader(title: title)) }
            for action in section.actions { menu.addItem(item(for: action)) }
        }
    }

    private func item(for action: ExtensionUI.Action) -> NSMenuItem {
        let item = NSMenuItem(title: action.title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.id
        item.image = action.image.flatMap { nsImage($0, side: 16) }
        return item
    }

    private func nsImage(_ image: ExtensionUI.Image, side: CGFloat) -> NSImage? {
        switch image {
        case .symbol(let name):
            return NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .asset(let path):
            let picture = NSImage(contentsOf: assets.appending(path: path))
            picture?.size = NSSize(width: side, height: side)
            return picture
        }
    }

    /// `stop` still answers the requests the action makes, so it runs to the end.
    @objc private func choose(_ item: NSMenuItem) {
        guard let action = item.representedObject as? String else { return }
        session?.send(.action(action))
        session?.stop(.closed)
    }
}
