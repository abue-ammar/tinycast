import AppKit
import Observation

@MainActor
@Observable
final class WidgetCoordinator {
    unowned let core: AppCore
    let flightTracker = FlightTracker()
    private(set) var history = WidgetHistory()
    private(set) var forecast: WidgetForecast?
    private(set) var weatherFailed = false
    private(set) var playback = PlayerService.Snapshot()
    private(set) var playerRefresh = 0
    private(set) var weatherRetry = 0
    private(set) var notesRetry = 0
    private var listedSource: NotesSource?
    private var listing: [NoteSummary]?
    private var pages: [LauncherWidget: Int] = [:]
    @ObservationIgnored private var playbackCommand: Task<Void, Never>?
    @ObservationIgnored private var pendingPlayerChange: PlayerService.Track?
    @ObservationIgnored private var retryWeatherAfter: Date?
    @ObservationIgnored private var weatherSource: WeatherPlace?

    init(core: AppCore) {
        self.core = core
    }

    isolated deinit { playbackCommand?.cancel() }

    var settings: AppSettings { core.settings }
    var layout: WidgetLayout {
        settings.widgetLayout.availableWidgets { core.extensionCoordinator.widgets[$0] != nil }
    }

    func extensionWidget(_ id: ExtensionCommandID) -> ExtensionWidgetSession? {
        core.extensionCoordinator.widgets[id]
    }

    func title(for kind: LauncherWidget) -> String {
        kind.title(in: core.extensionCoordinator)
    }
    var player: PlayerService.State { playback.state }

    struct NotesSource: Equatable, Sendable {
        let folder: URL
        let summaries: [NoteSummary]?

        @MainActor init(store: NotesStore) {
            folder = store.notesDirectory
            summaries = store.isLoaded ? store.summaries : nil
        }

        @concurrent func list() async -> [NoteSummary]? {
            guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
            return try? NotesRepository(notesDirectory: folder).list(createIfMissing: false)
        }
    }

    var notesSource: NotesSource? {
        settings.notesEnabled ? NotesSource(store: core.notesStore) : nil
    }

    var notesLoading: Bool {
        guard let source = notesSource else { return false }
        return source.summaries == nil && source != listedSource
    }

    var notesFailed: Bool { listing == nil && listedSource != nil && listedSource == notesSource }

    func layoutChanged() {
        let retained = Set(layout.slots.map(\.kind))
        pages = pages.filter { retained.contains($0.key) }
        if !retained.contains(.notes) { clearNotes() }
        if layout.hidden || !retained.contains(.nowPlaying) { stopPlayer(keepingArtwork: false) }
        history.retain(retained)
    }

    func clearNotes() {
        listedSource = nil
        listing = nil
    }

    var notes: [NoteSummary] {
        guard let source = notesSource else { return [] }
        return source == listedSource ? listing ?? [] : source.summaries ?? []
    }

    var now: Date { core.meetingClock.now }

    var agendaStatus: WidgetStatus {
        guard core.calendarCoordinator.cardedMeeting != nil else { return .noEvents }
        return WidgetStatus(
            title: LauncherWidget.agenda.title, detail: String(localized: "No other meetings"))
    }

    var agenda: [MeetingEvent] {
        guard settings.calendarEnabled, core.calendarStore.access == .granted else { return [] }
        let current = core.calendarCoordinator.cardedMeeting?.id
        return core.calendarCoordinator.agenda.filter { $0.id != current }
    }

    var chats: [ChatConversation] {
        settings.aiEnabled ? core.chatHistory.conversations : []
    }

    var replying: Set<UUID> { core.aiChats.answeringIDs }

    struct UsageReading: Identifiable {
        let provider: PlanUsage.Provider
        let window: PlanUsage.Window
        let status: String?
        var id: String { provider.rawValue + "." + window.id }
    }

    var usage: [UsageReading] {
        guard settings.aiEnabled else { return [] }
        let now = Date()
        return core.planUsageCoordinator.availableProviders.flatMap { provider -> [UsageReading] in
            guard let entry = core.planUsage.entries[provider], let usage = entry.usage else { return [] }
            let status: String?
            switch entry.note(at: now) {
            case .refreshFailed?: status = String(localized: "Couldn't refresh")
            case .updated(let age)?:
                let duration = PlanUsageFormat.duration(age, locale: .current)
                status = String(localized: "Updated \(duration) ago")
            case nil: status = nil
            }
            return usage.windows.map { UsageReading(provider: provider, window: $0, status: status) }
        }
    }

    var hasUsageProvider: Bool { !core.planUsageCoordinator.availableProviders.isEmpty }

    var usageStatus: WidgetStatus {
        if usageLoading {
            return .loading(LauncherWidget.aiUsage.title, detail: String(localized: "Checking usage…"))
        }
        return hasUsageProvider ? .retry(String(localized: "Couldn't read usage")) : .noUsage
    }

    private var usageLoading: Bool {
        core.planUsageCoordinator.isCheckingProviders
            || core.planUsage.entries.values.contains(where: \.isRefreshing)
    }

    func setup(for widget: LauncherWidget) -> (tab: SettingsTab, status: WidgetStatus)? {
        switch widget {
        case .agenda where !settings.calendarEnabled: (.calendar, .calendarOff)
        case .agenda where core.calendarStore.access != .granted: (.calendar, .calendarAccess)
        case .notes where !settings.notesEnabled: (.notes, .notesOff)
        case .aiUsage, .chatSessions: settings.aiEnabled ? nil : (.ai, .aiOff)
        case .weather where settings.weatherPlace == nil: (.widgets, .chooseCity)
        case .flightTracker where settings.widgetFlight == nil: (.widgets, .addFlight)
        default: nil
        }
    }

    func setUsageVisible(_ visible: Bool) {
        core.planUsageCoordinator.setWidgetVisible(visible)
    }

    var flightNumber: FlightNumber? {
        guard !layout.hidden, layout.index(of: .flightTracker) != nil else { return nil }
        return settings.widgetFlight
    }

    var flight: FlightTracker.Snapshot? {
        guard let snapshot = flightTracker.snapshot, snapshot.number == flightNumber else { return nil }
        return snapshot
    }

    func observeFlight(_ number: FlightNumber, in mode: PaletteMode) async {
        func current() -> Bool {
            core.palette.isVisible && core.palette.mode == mode && number == flightNumber
                && (mode != .launcher || core.palette.query.isEmpty)
        }
        while !Task.isCancelled, current() {
            await flightTracker.update(number, isCurrent: current)
            guard !Task.isCancelled, current(),
                let interval = flight?.updateInterval(showingDetails: mode == .flightDetails)
            else { return }
            try? await Task.sleep(for: interval, tolerance: .seconds(1))
        }
    }

    func collect(_ kinds: Set<LauncherWidget>) async {
        guard !kinds.isEmpty else { return }
        var last: WidgetCounters?
        while !Task.isCancelled {
            let counters = await SystemMetricReader.read(kinds)
            guard !Task.isCancelled else { return }
            history.append(WidgetMetrics(counters, since: last))
            let delay: Duration = last == nil ? .milliseconds(350) : .seconds(1)
            last = counters
            try? await Task.sleep(for: delay, tolerance: .milliseconds(75))
        }
    }

    func loadNotes(_ source: NotesSource) async {
        while !Task.isCancelled, source == notesSource {
            let summaries = await source.list()
            guard !Task.isCancelled, source == notesSource else { return }
            listedSource = source
            if summaries != listing { listing = summaries }
            try? await Task.sleep(for: .seconds(30), tolerance: .seconds(1))
        }
    }

    func observeWeather(_ place: WeatherPlace) async {
        let file = await WeatherService.cacheFile()
        guard !Task.isCancelled, settings.weatherPlace == place else { return }
        if weatherSource != place {
            let snapshot = await WeatherService.cached(for: place, file: file)
            guard !Task.isCancelled, settings.weatherPlace == place else { return }
            weatherSource = place
            forecast = snapshot
            retryWeatherAfter = nil
            weatherFailed = false
        }
        while !Task.isCancelled, settings.weatherPlace == place {
            if let next = retryWeatherAfter ?? forecast?.nextRequest, next > Date() {
                try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow))
                continue
            }
            do {
                let result = try await WeatherService.refresh(place, previous: forecast, file: file)
                guard !Task.isCancelled, settings.weatherPlace == place else { return }
                forecast = result
                weatherFailed = false
                retryWeatherAfter = nil
            } catch {
                guard !Task.isCancelled, settings.weatherPlace == place else { return }
                weatherFailed = true
                retryWeatherAfter = Date().addingTimeInterval(300)
            }
        }
    }

    func observePlayer() async {
        let previous = pendingPlayerChange
        pendingPlayerChange = nil
        var value = await PlayerService.refresh(after: previous)
        while !Task.isCancelled {
            if player != value {
                let snapshot = await playback.updating(to: value)
                guard !Task.isCancelled, layout.visible.contains(where: { $0.kind == .nowPlaying })
                else { return }
                playback = snapshot
            }
            try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(200))
            guard !Task.isCancelled else { return }
            value = await PlayerService.read()
        }
    }

    func stopPlayer(keepingArtwork: Bool = true) {
        playback.suspend(keepingArtwork: keepingArtwork)
        pendingPlayerChange = nil
        playbackCommand?.cancel()
        playbackCommand = nil
    }

    func retryLoad(_ kind: LauncherWidget) {
        if kind == .weather {
            retryWeatherAfter = nil
            weatherRetry += 1
        } else if kind == .notes {
            notesRetry += 1
        }
    }

    func pageIndex(_ widget: LauncherWidget, count: Int) -> Int {
        min(pages[widget] ?? 0, max(0, count - 1))
    }

    func capacity(_ widget: LauncherWidget, count: Int = 0) -> Int {
        let span = layout.slots.first { $0.kind == widget }?.span ?? 3
        let columns = max(1, span / 3)
        switch widget {
        case .weather: return span <= 4 ? 1 : min(9, span - 2)
        case .agenda: return span == 3 ? 1 : columns * 2
        case .aiUsage: return count > 4 ? columns * 2 : min(4, span / 2)
        case .notes, .chatSessions: return columns * 2
        case .worldClocks, .extensionCommand: return columns * 3
        default: return 1
        }
    }

    func pageCount(_ widget: LauncherWidget) -> Int {
        guard setup(for: widget) == nil else { return 1 }
        let count: Int
        switch widget {
        case .weather: count = forecast?.remaining(at: Date()).count ?? 0
        case .agenda: count = agenda.count
        case .worldClocks: count = layout.zones.count
        case .extensionCommand(let id): count = extensionWidget(id)?.snapshot?.rows.count ?? 0
        case .notes: count = layout.hideTitles ? 0 : notes.count
        case .chatSessions: count = layout.hideTitles ? 0 : chats.count
        case .aiUsage: count = usage.count
        default: return 1
        }
        let perPage = capacity(widget, count: count)
        return min(4, max(1, (count + perPage - 1) / perPage))
    }

    func page(_ widget: LauncherWidget, by delta: Int) {
        let count = pageCount(widget)
        guard count > 1 else { return }
        pages[widget] = (pageIndex(widget, count: count) + delta + count) % count
    }

    func visible<T>(_ items: [T], for widget: LauncherWidget) -> ArraySlice<T> {
        let size = capacity(widget, count: items.count)
        let start = pageIndex(widget, count: min(4, (items.count + size - 1) / size)) * size
        return items.dropFirst(start).prefix(size)
    }

    func performPlayerAction(_ state: PlayerService.State, _ command: PlayerService.Command) {
        guard playbackCommand == nil else { return }
        switch state {
        case .loading: return
        case .idle:
            openApp(PlayerService.Player.music.bundleID)
        case .denied:
            openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        case .unavailable:
            playerRefresh += 1
        case .track(let track) where !track.commands.contains(command):
            if command == .toggle { openApp(track.target.player.bundleID) }
        case .connect, .track:
            playbackCommand = Task { [weak self] in
                do {
                    if case .track(let track) = state {
                        try await PlayerService.send(command, for: track)
                    } else if case .connect(let target) = state {
                        await PlayerService.connect(target)
                    }
                } catch {
                    if !Task.isCancelled { self?.core.showMessage(error.localizedDescription, tone: .danger) }
                }
                guard !Task.isCancelled, let self else { return }
                playbackCommand = nil
                pendingPlayerChange = state.track
                playerRefresh += 1
            }
        }
    }
}
