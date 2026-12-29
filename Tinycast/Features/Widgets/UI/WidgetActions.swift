import CalculatorEngine
import AppKit

extension LauncherWidget {
    func hasPrimaryAction(player: @autoclosure () -> PlayerService.State) -> Bool {
        self != .nowPlaying || player() != .loading
    }
}

extension WidgetCoordinator {
    func showSettings(_ tab: SettingsTab = .widgets, revealing target: SettingsTarget? = nil) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        core.settingsCoordinator.showSettings(tab: tab, revealing: target)
    }

    func openURL(_ value: String) {
        guard let url = URL(string: value) else { return }
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    func openApp(_ identifier: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { return }
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.launch(url)
    }

    func showMeeting(_ meeting: MeetingEvent) {
        guard let current = agenda.first(where: { $0.id == meeting.id && $0.start == meeting.start }) else {
            return
        }
        core.calendarCoordinator.showDetails(of: current)
    }

    func showNote(_ id: NoteID, in folder: URL) {
        guard settings.notesEnabled, folder == notesFolder, notes.contains(where: { $0.id == id }) else {
            return
        }
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        core.notesCoordinator.open(id)
    }

    var notesFolder: URL { core.notesStore.notesDirectory }

    func showChat(_ id: UUID) {
        guard chats.contains(where: { $0.id == id }) else { return }
        core.quickAICoordinator.continueInChat(id: id)
    }

    func copyTime(_ zone: TimeZone) {
        copy(CalcTimeZone.clockString(Date(), zone: zone, calendar: .current))
    }

    func copy(_ text: String) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        if Paster.copyPlainText(text) {
            core.showMessage(String(localized: "Copied to Clipboard"))
        } else {
            core.showMessage(String(localized: "Couldn’t copy to clipboard."), tone: .danger)
        }
    }

    func primaryTitle(_ kind: LauncherWidget) -> String {
        if let setup = setup(for: kind) {
            return setup.tab == .widgets ? setup.status.detail : setup.tab.title
        }
        switch kind {
        case .extensionCommand: return title(for: kind)
        case .weather:
            if weatherFailed { return String(localized: "Retry") }
            return capacity(kind) == 1 ? String(localized: "Next Hour") : String(localized: "Next Page")
        case .flightTracker: return flightAction.title
        case .agenda:
            return capacity(kind) == 1 && !agenda.isEmpty
                ? String(localized: "Show Details") : CommandID.mySchedule.name
        case .worldClocks:
            if let city = visible(layout.zones, for: kind).first.flatMap(TimeZone.init(identifier:)) {
                return String(localized: "Copy Time") + " · " + CalcTimeZone.label(for: city)
            }
            return String(localized: "Copy Time")
        case .notes: return notesFailed ? String(localized: "Retry") : CommandID.searchNotes.name
        case .aiUsage: return hasUsageProvider ? String(localized: "Refresh") : SettingsTab.ai.title
        case .chatSessions: return String(localized: "Chat History")
        case .nowPlaying:
            switch player {
            case .loading: return String(localized: "Loading…")
            case .idle: return String(localized: "Open Music")
            case .connect: return String(localized: "Connect")
            case .denied: return String(localized: "Open System Settings")
            case .unavailable: return String(localized: "Retry")
            case .track(let track):
                guard track.commands.contains(.toggle) else { return String(localized: "Open") }
                return track.playing ? String(localized: "Pause") : String(localized: "Play")
            }
        case .cpu, .network, .memory: return String(localized: "Open Activity Monitor")
        }
    }

    func activate(_ kind: LauncherWidget) {
        guard layout.visible.contains(where: { $0.kind == kind }) else { return }
        if let setup = setup(for: kind) {
            return showSettings(
                setup.tab, revealing: kind == .flightTracker ? .section(.widgetsFlightTracker) : nil)
        }
        switch kind {
        case .extensionCommand(let id):
            guard core.extensionCoordinator.widgetTarget(id) != nil else { return }
            core.extensionCoordinator.run(id)
        case .weather:
            if weatherFailed { retryLoad(kind) } else { page(kind, by: 1) }
        case .flightTracker: performFlightAction(flightAction)
        case .agenda:
            if capacity(kind) == 1, let meeting = visible(agenda, for: kind).first {
                showMeeting(meeting)
            } else {
                core.calendarCoordinator.showSchedule()
            }
        case .worldClocks:
            if let zone = visible(layout.zones, for: kind).first.flatMap(TimeZone.init(identifier:)) {
                copyTime(zone)
            }
        case .notes:
            if notesFailed { retryLoad(kind) } else { core.launcherCoordinator.runCommand(.searchNotes) }
        case .aiUsage:
            if !hasUsageProvider {
                showSettings(.ai)
            } else {
                core.planUsageCoordinator.refresh()
            }
        case .chatSessions: core.quickAICoordinator.showHistory()
        case .nowPlaying: performPlayerAction(player, .toggle)
        case .cpu, .memory, .network: openApp("com.apple.ActivityMonitor")
        }
    }

    private enum FlightAction {
        case open, retry, settings

        var title: String {
            switch self {
            case .open: String(localized: "Open Flight Tracker")
            case .retry: String(localized: "Retry")
            case .settings: String(localized: "Flight Settings")
            }
        }
    }

    private var flightAction: FlightAction {
        switch flight?.result {
        case .found: .open
        case .unavailable: .retry
        default: .settings
        }
    }

    private func performFlightAction(_ action: FlightAction) {
        switch action {
        case .open:
            if flight?.result.route != nil { core.paletteCoordinator.navigate(to: .flightDetails) }
        case .retry: refreshFlight()
        case .settings: showSettings(revealing: .section(.widgetsFlightTracker))
        }
    }

    func refreshFlight() {
        if let flightNumber { flightTracker.refresh(flightNumber) }
    }

    func resizeSelected(by step: Int) -> Bool {
        let palette = core.palette
        let layout = self.layout
        guard palette.mode == .launcher, !palette.menuOpen,
            !palette.isComposing, palette.query.isEmpty, palette.selection == 0,
            let kind = core.paletteCoordinator.presentation.selectedWidget(
                palette.selectedWidget, in: layout.visible), !layout.sizes.isEmpty,
            layout.slots.count == settings.widgetLayout.slots.count
        else { return false }
        if let size = layout.size(for: kind, step: step) { settings.widgetLayout.resize(kind, to: size) }
        return true
    }

    struct MenuSource: Equatable {
        let kind: LauncherWidget
        let layout: WidgetLayout
        let setup: SettingsTab?
        let folder: URL?
        let place: WeatherPlace?
        let flight: FlightNumber?
        let player: PlayerService.Target?
        let hasPrimaryAction: Bool
        let widgetSession: ObjectIdentifier?
    }

    func menuSource(_ kind: LauncherWidget) -> MenuSource {
        MenuSource(
            kind: kind, layout: layout, setup: setup(for: kind)?.tab,
            folder: kind == .notes ? notesFolder : nil,
            place: kind == .weather ? settings.weatherPlace : nil,
            flight: kind == .flightTracker ? flightNumber : nil,
            player: kind == .nowPlaying ? player.target : nil,
            hasPrimaryAction: kind.hasPrimaryAction(player: player),
            widgetSession: widgetSessionID(kind))
    }

    private func widgetSessionID(_ kind: LauncherWidget) -> ObjectIdentifier? {
        guard case .extensionCommand(let id) = kind else { return nil }
        return extensionWidget(id).map(ObjectIdentifier.init)
    }

    func actions(_ kind: LauncherWidget) -> PopoverMenuContent {
        let source = menuSource(kind)
        let layout = source.layout
        let snapshot = kind == .nowPlaying ? player : .idle
        let flightTarget = kind == .flightTracker ? flightAction : nil
        var items: [PopoverMenuItem] = []
        func add(
            _ title: String, _ symbol: String, section: Bool = false, shortcut: String? = nil,
            action: @escaping () -> Void
        ) {
            items.append(
                PopoverMenuItem(title: title, systemImage: symbol, startsSection: section, shortcut: shortcut)
                {
                    guard self.menuSource(kind) == source,
                        self.layout.visible.contains(where: { $0.kind == kind })
                    else { return }
                    action()
                })
        }
        let target = kind == .agenda ? visible(agenda, for: kind).first : nil
        if !source.hasPrimaryAction {
            items.append(PopoverMenuItem(title: primaryTitle(kind), icon: .blank, isLoading: true) {})
        } else {
            add(primaryTitle(kind), kind.symbol, shortcut: "↵") {
                if kind == .nowPlaying {
                    self.performPlayerAction(snapshot, .toggle)
                } else if let flightTarget {
                    self.performFlightAction(flightTarget)
                } else if let target, self.capacity(kind) == 1 {
                    self.showMeeting(target)
                } else {
                    self.activate(kind)
                }
            }
        }
        if source.setup == nil {
            switch kind {
            case .extensionCommand(let id):
                let label =
                    extensionWidget(id)?.failed == true
                    ? String(localized: "Retry") : String(localized: "Refresh")
                add(label, "arrow.clockwise") { self.extensionWidget(id)?.refresh() }
            case .flightTracker:
                if flightTarget != .retry {
                    add(String(localized: "Refresh"), "arrow.clockwise") { self.refreshFlight() }
                }
                if flightTarget != .settings {
                    add(FlightAction.settings.title, "gearshape") { self.performFlightAction(.settings) }
                }
            case .agenda where capacity(kind) > 1:
                for meeting in visible(agenda, for: kind) {
                    add(meeting.title, "calendar") { self.showMeeting(meeting) }
                }
            case .worldClocks:
                for zone in layout.zones.compactMap(TimeZone.init(identifier:)) {
                    add(CalcTimeZone.label(for: zone), "doc.on.doc") { self.copyTime(zone) }
                }
            case .notes:
                add(CommandID.createNote.name, "square.and.pencil") {
                    guard self.settings.notesEnabled else { return }
                    self.core.launcherCoordinator.runCommand(.createNote)
                }
                if !layout.hideTitles {
                    let folder = notesFolder
                    for note in visible(notes, for: kind) {
                        add(note.displayTitle, "text.page") { self.showNote(note.id, in: folder) }
                    }
                }
            case .chatSessions where !layout.hideTitles:
                for chat in visible(chats, for: kind) {
                    add(chat.displayTitle, "bubble.left") { self.showChat(chat.id) }
                }
            case .aiUsage:
                add(SettingsTab.ai.title, "gearshape") { self.core.planUsageCoordinator.showSettings() }
            case .nowPlaying:
                if snapshot.track?.commands.contains(.previous) == true {
                    add(String(localized: "Previous Track"), "backward.fill") {
                        self.performPlayerAction(snapshot, .previous)
                    }
                }
                if snapshot.track?.commands.contains(.next) == true {
                    add(String(localized: "Next Track"), "forward.fill") {
                        self.performPlayerAction(snapshot, .next)
                    }
                }
            default: break
            }
            if pageCount(kind) > 1 {
                add(String(localized: "Previous Page"), "chevron.up", shortcut: "⇧⌘↑") {
                    self.page(kind, by: -1)
                }
                add(String(localized: "Next Page"), "chevron.down", shortcut: "⇧⌘↓") {
                    self.page(kind, by: 1)
                }
            }
        }
        add(CommandID.manageWidgets.name, CommandID.manageWidgets.sfSymbol, section: true) {
            self.showSettings()
        }
        if let index = layout.index(of: kind) {
            let stored = settings.widgetLayout
            if index > 0, let left = stored.index(of: layout.slots[index - 1].kind) {
                add(String(localized: "Move Left"), "arrow.left") {
                    self.settings.widgetLayout.move(kind, to: left)
                }
            }
            if index + 1 < layout.slots.count, let right = stored.index(of: layout.slots[index + 1].kind) {
                add(String(localized: "Move Right"), "arrow.right") {
                    self.settings.widgetLayout.move(kind, to: right)
                }
            }
            for width in layout.sizes
            where layout.slots.count == stored.slots.count && width != layout.slots[index].span {
                let grow = width == layout.size(for: kind, step: 1)
                let shrink = width == layout.size(for: kind, step: -1)
                add(
                    WidgetLayout.widthLabel(width), "arrow.left.and.right",
                    shortcut: grow ? "⌘+" : shrink ? "⌘−" : nil
                ) {
                    self.settings.widgetLayout.resize(kind, to: width)
                }
            }
        }
        add(String(localized: "Remove Widget"), "minus.circle") { self.settings.widgetLayout.remove(kind) }
        return PopoverMenuContent(header: title(for: kind), items: items)
    }
}
