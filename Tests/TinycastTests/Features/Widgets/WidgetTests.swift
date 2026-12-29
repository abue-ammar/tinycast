import CoreGraphics
import Foundation
import MapKit
import Testing

@testable import Tinycast

extension WidgetsSuite {
    @Suite("Catalog")
    struct WidgetTests {
        @MainActor
        @Test func onlyTheLoadingPlayerHidesItsPrimaryAction() {
            #expect(!LauncherWidget.nowPlaying.hasPrimaryAction(player: .loading))
            #expect(LauncherWidget.nowPlaying.hasPrimaryAction(player: .idle))
            #expect(LauncherWidget.weather.hasPrimaryAction(player: .loading))
        }

        @Test func onlyIdlePlaybackUsesTheLeadingPlaySymbol() {
            #expect(WidgetStatus.idle.icon == .play)
            #expect(WidgetStatus.loading("Weather").icon == .loading)
            #expect(WidgetStatus.loading("AI Usage", detail: "Checking usage…").icon == .loading)
            let messages: [WidgetStatus] = [
                .chooseCity, .addFlight, .calendarAccess, .calendarOff, .notesOff, .aiOff,
                .noEvents, .noNotes, .noChats, .noUsage, .retry("Weather unavailable")
            ]
            for message in messages {
                #expect(message.icon == .corner)
            }
        }

        @Test(arguments: [LauncherWidget.notes, .chatSessions])
        func hiddenItemsShowCountsWithoutReportingAnEmptyList(_ kind: LauncherWidget) throws {
            let empty = try #require(WidgetStatus.recent(kind, count: 0, hideTitles: true))
            #expect(empty.title == (kind == .notes ? "No notes yet" : "No chats yet"))
            let hidden = try #require(WidgetStatus.recent(kind, count: 2, hideTitles: true))
            #expect(hidden.title == kind.title)
            #expect(hidden.detail == 2.formatted())
            #expect(WidgetStatus.recent(kind, count: 2, hideTitles: false) == nil)
        }

        @Test func aFreshUpArrowRequiresAnEmptySearchAndNoCompactShortcut() {
            func enters(
                query: String = "", hasWidgets: Bool = true, bare: Bool = true,
                repeated: Bool = false, shortcut: Bool = false
            ) -> Bool {
                WidgetNavigation.canEnter(
                    query: query, hasWidgets: hasWidgets, bare: bare,
                    repeated: repeated, shortcutSelected: shortcut)
            }
            #expect(enters())
            #expect(!enters(query: " "))
            #expect(!enters(query: "music"))
            #expect(!enters(hasWidgets: false))
            #expect(!enters(bare: false))
            #expect(!enters(repeated: true))
            #expect(!enters(shortcut: true))
            #expect(WidgetNavigation.landing(hasWidgets: true, count: 3) == 1)
            #expect(WidgetNavigation.landing(hasWidgets: true, count: 1) == 0)
            #expect(WidgetNavigation.landing(hasWidgets: false, count: 3) == 0)
        }

        @MainActor @Test func preserveCardAcrossBackNavigationAndResetOnSummon() {
            let palette = PaletteState()
            palette.prepare(mode: .launcher)
            palette.selectedWidget = .network
            palette.push(mode: .fileSearch)
            #expect(palette.pop(preservingSelection: true))
            #expect(palette.selectedWidget == .network)
            palette.prepare(mode: .launcher)
            #expect(palette.selectedWidget == nil)
        }

        @MainActor @Test func compactWidgetsAreOptInAndLeaveShortcutsIntact() throws {
            let scratch = try ScratchDefaults("compact-widgets")
            let settings = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            settings.compactBarCommands = [.searchQuicklinks]
            let binding = SettingsFileBinding(
                .showWidgetsInCompactMode, settings, \.showWidgetsInCompactMode)
            #expect(binding.read() == .bool(false))
            #expect(binding.write(.bool(true)).isEmpty)
            settings.compactMode = false
            let reopened = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            #expect(!reopened.compactMode)
            #expect(reopened.showWidgetsInCompactMode)
            reopened.compactMode = true
            #expect(reopened.showWidgetsInCompactMode)
            #expect(reopened.compactBarCommands == [.searchQuicklinks])
            #expect(SyncSettingScope.category(of: .showWidgetsInCompactMode) == .windowMode)
        }

        @MainActor @Test func layoutAndLocalWeatherPlaceSurviveRelaunch() throws {
            let scratch = try ScratchDefaults("widget-layout")
            let settings = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            #expect(settings.widgetLayout.visible.isEmpty)
            settings.widgetLayout.add(.notes)
            settings.widgetLayout.add(.weather)
            settings.widgetLayout.resize(.weather, to: 8)
            settings.widgetLayout.hideTitles = true
            settings.widgetLayout.zones = ["Asia/Dhaka"]
            settings.weatherPlace = WeatherPlace(
                city: "Tokyo", latitude: 35.676, longitude: 139.65, zone: "Asia/Tokyo")
            let copied = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            #expect(copied.weatherPlace == settings.weatherPlace)
            #expect(copied.widgetLayout == settings.widgetLayout)
            let file = SettingsFileFormat.render([.widgetLayout: copied.widgetLayout.settingsJSON])
            let value = try #require(try SettingsFileFormat.parse(file).values[.widgetLayout])
            #expect(WidgetLayout(settingsJSON: value) == settings.widgetLayout)
            #expect(SettingsFileKey(rawValue: "appearance.weatherPlace") == nil)
            settings.weatherPlace = nil
            #expect(scratch.defaults.data(forKey: AppSettingsKey.weatherPlace.rawValue) == nil)
            scratch.defaults.set(Data("{}".utf8), forKey: AppSettingsKey.widgetLayout.rawValue)
            #expect(
                AppSettings(defaults: scratch.defaults, domain: scratch.name).widgetLayout == WidgetLayout())
        }

        @Test func allElevenOrderedWidthsRoundTrip() throws {
            var layout = WidgetLayout()
            #expect(layout.visible.isEmpty)
            #expect(LauncherWidget.builtIns.count == 11)
            var shapes = Set<[Int]>()
            for kind in LauncherWidget.builtIns.prefix(4) {
                layout.add(kind)
                shapes.insert(layout.slots.map(\.span))
                for slot in layout.slots {
                    for width in layout.sizes {
                        var changed = layout
                        changed.resize(slot.kind, to: width)
                        #expect(WidgetLayout.valid(changed))
                        #expect(WidgetLayout(settingsJSON: changed.settingsJSON) == changed)
                        let data = try JSONEncoder().encode(changed)
                        #expect(try JSONDecoder().decode(WidgetLayout.self, from: data) == changed)
                        shapes.insert(changed.slots.map(\.span))
                    }
                }
            }
            #expect(shapes.count == 11)
        }

        @Test func addingRemovingMovingAndReplacingPreserveAValidLayout() {
            var layout = WidgetLayout()
            layout.add(.agenda)
            layout.add(.network)
            layout.add(.notes)
            layout.resize(.agenda, to: 6)
            layout.move(.agenda, to: 1)
            #expect(layout.slots.map(\.span) == [3, 6, 3])
            layout.hidden = true
            #expect(layout.visible.isEmpty)
            layout.add(.memory, replacing: .agenda)
            #expect(layout.visible.map(\.kind) == [.network, .memory, .notes])
            #expect(layout.visible.map(\.span) == [3, 6, 3])
            #expect(layout.size(for: .memory, step: 1) == nil)
            #expect(layout.size(for: .memory, step: -1) == 4)
            layout.add(.weather)
            layout.add(.cpu)
            layout.add(.notes, replacing: .network)
            #expect(layout.slots.map(\.kind) == [.network, .memory, .notes, .weather])
            layout.remove(.notes)
            #expect(layout.visible.map(\.span) == [4, 4, 4])
            #expect(layout.adjacent(to: .network, by: -1) == .network)
            #expect(layout.adjacent(to: .network, by: 1) == .memory)
            #expect(layout.adjacent(to: .weather, by: 1) == .weather)
        }

        @Test func extensionSlotsUseStableCommandIDsAndKeepBuiltInSpellings() throws {
            let id = ExtensionCommandID(extensionID: "sample", command: "show-builds")
            let widget = LauncherWidget.extensionCommand(id)
            var layout = WidgetLayout()
            layout.add(.worldClocks)
            layout.add(widget)
            layout.move(widget, to: 0)
            layout.resize(widget, to: 4)
            let data = try JSONEncoder().encode(layout)
            let saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let slots = try #require(saved["slots"] as? [[String: Any]])
            #expect(slots.compactMap { $0["kind"] as? String } == [id.entryID, "worldClocks"])
            #expect(try JSONDecoder().decode(WidgetLayout.self, from: data) == layout)
            #expect(WidgetLayout(settingsJSON: layout.settingsJSON) == layout)
            #expect(layout.availableWidgets { $0 == id } == layout)
            let disabled = layout.availableWidgets { _ in false }
            #expect(disabled.visible == [.init(kind: .worldClocks, span: 12)])
            #expect(layout.visible.map(\.span) == [4, 8])
            #expect(LauncherWidget(rawValue: "extension-command:sample/") == nil)
            #expect(LauncherWidget(rawValue: "extension-command:../bad") == nil)
            layout.remove(.worldClocks)
            #expect(layout.availableWidgets { _ in false }.visible.isEmpty)
        }

        @Test func rejectCorruptWidthsDuplicateCardsAndUnknownZones() {
            func decode(_ name: String, _ span: Double, zones: [String] = ["Asia/Dhaka"]) -> WidgetLayout? {
                WidgetLayout(
                    settingsJSON: .object([
                        "cards": .array([
                            .object(["id": .string("notes"), "span": .number(6)]),
                            .object(["id": .string(name), "span": .number(span)])
                        ]),
                        "hidden": .bool(false), "hideTitles": .bool(true), "zones": zones.settingsJSON
                    ]))
            }
            #expect(decode("cpu", 6)?.hideTitles == true)
            #expect(decode("notes", 6) == nil)
            #expect(decode("unknown", 6) == nil)
            #expect(decode("agenda", 3) == nil)
            #expect(decode("agenda", 6.1) == nil)
            #expect(decode("agenda", Double.greatestFiniteMagnitude) == nil)
            #expect(decode("agenda", 6, zones: []) == nil)
            #expect(decode("agenda", 6, zones: ["Asia/Dhaka", "Asia/Dhaka"]) == nil)
            #expect(decode("agenda", 6, zones: ["not-a-zone"]) == nil)
        }

        @MainActor @Test func aMeetingDueOnReopenOnlyTakesSelectionAfterAReset() {
            let palette = PaletteState()
            var layout = WidgetLayout()
            layout.add(.notes)
            for reset in [true, false] {
                palette.noteVisible(false)
                if reset { palette.prepare(mode: .launcher) }
                let hidden = WidgetNavigation(
                    slots: layout.slots, meetingID: nil, isPoppedToRoot: palette.isPoppedToRoot)
                palette.noteVisible(true)
                let shown = WidgetNavigation(
                    slots: layout.slots, meetingID: "due", isPoppedToRoot: palette.isPoppedToRoot)
                #expect(!shown.isPoppedToRoot)
                #expect(shown.selection(after: hidden, at: 1, count: 3) == (reset ? 1 : 2))
            }
        }

        @Test func joinWindowAndWidgetChangesPreserveTheSelectedFavorite() {
            let empty = WidgetNavigation(slots: [], meetingID: nil)
            var layout = WidgetLayout()
            layout.add(.notes)
            layout.add(.agenda)
            let row = WidgetNavigation(slots: layout.slots, meetingID: nil)
            let meeting = WidgetNavigation(slots: layout.slots, meetingID: "today")
            #expect(row.selection(after: empty, at: 0, count: 4) == 1)
            #expect(meeting.selection(after: row, at: 1, count: 5) == 2)
            #expect(row.selection(after: meeting, at: 2, count: 4) == 1)
            #expect(row.selection(after: meeting, at: 1, count: 4) == 1)
            #expect(meeting.selection(after: row, at: 0, count: 5) == 0)
            #expect(empty.selection(after: meeting, at: 4, count: 3) == 2)
            #expect(empty.selection(after: row, at: 0, count: 0) == 0)
            layout.remove(.agenda)
            let reduced = WidgetNavigation(slots: layout.slots, meetingID: nil)
            #expect(reduced.card(after: row, selected: .agenda) == .notes)
            #expect(meeting.card(after: row, selected: .agenda) == .agenda)
        }

        @Test func ratesUseElapsedTimeAndIgnoreInterfaceChanges() throws {
            let start = ContinuousClock.now
            let first = WidgetCounters(
                time: start, links: [1: .init(received: 50, sent: 1), 2: .init(received: 500, sent: 200)])
            let last = WidgetCounters(
                time: start + .seconds(2),
                links: [
                    1: .init(received: 750, sent: 251), 2: .init(received: 1, sent: 0),
                    3: .init(received: 9000, sent: 5000)
                ])
            let sample = try #require(WidgetMetrics(last, since: first).rates)
            #expect(sample.down == 350)
            #expect(sample.up == 125)
            #expect(WidgetMetrics(first, since: nil).rates == nil)
            #expect(WidgetMetrics(first, since: last).rates == nil)
            let switched = WidgetCounters(
                time: start + .seconds(1), links: [4: .init(received: 1000, sent: 1)])
            #expect(WidgetMetrics(switched, since: first).rates == nil)
            let wake = WidgetCounters(time: start + .seconds(90), links: last.links)
            #expect(WidgetMetrics(wake, since: first).rates == nil)
        }

        @Test func cpuHandlesTickWrapAndIncludesNiceTime() throws {
            let first = WidgetCounters.CPU(user: UInt32.max - 1, system: 12, idle: 15, nice: 0)
            let last = WidgetCounters.CPU(user: 0, system: 14, idle: 20, nice: 1)
            #expect(first.usage(since: first) == nil)
            let usage = try #require(last.usage(since: first))
            #expect(usage.user == 0.3)
            #expect(usage.system == 0.2)
            #expect(usage.total == 0.5)
        }

        @Test func boundedHistoryDropsExpiredSamples() {
            var history = WidgetHistory()
            let start = ContinuousClock.now
            for second in 0...90 {
                let memory = WidgetMetrics.Memory(used: 24, total: 32)
                history.append(
                    WidgetMetrics(.init(time: start + .seconds(second), memory: memory), since: nil))
            }
            #expect(history.points.count == 61)
            #expect(history.points.first?.memory?.fraction == 0.75)
            history.append(WidgetMetrics(.init(time: start + .seconds(160)), since: nil))
            #expect(history.points.count == 1)
            #expect(history.points.last?.startsSegment == true)
            history.retain([.notes])
            #expect(history.points.isEmpty)
        }

        private final class CityCompleter: MKLocalSearchCompleter {
            private var text = ""
            var suggestions = [MKLocalSearchCompletion(), MKLocalSearchCompletion()]

            override var queryFragment: String {
                get { text }
                set { text = newValue }
            }

            override var results: [MKLocalSearchCompletion] { suggestions }
        }

        @MainActor @Test func changingTheCityQueryDiscardsLateResultsAndPendingReturn() {
            var requests: [CityCompleter] = []
            let search = WeatherCitySearch {
                let request = CityCompleter()
                requests.append(request)
                return request
            }
            search.query = "   "
            #expect(!search.busy)
            #expect(requests.isEmpty)
            search.query = " Dhaka "
            search.submit()
            search.query = "London"
            #expect(requests[0].queryFragment == "Dhaka")
            search.completerDidUpdateResults(requests[0])
            #expect(search.busy)
            #expect(search.matches.isEmpty)
            search.completerDidUpdateResults(requests[1])
            #expect(!search.busy)
            #expect(search.choice == nil)
            #expect(search.matches.count == 2)
            #expect(search.move(by: -1))
            #expect(search.highlight == 0)
            #expect(search.move(by: 1))
            #expect(search.move(by: 1))
            #expect(search.highlight == 1)
            search.submit()
            #expect(search.choice === requests[1].suggestions.last)
            search.query = ""
            #expect(!search.busy)
            #expect(search.choice == nil)
            #expect(!search.move(by: 1))
        }

        @MainActor @Test func citySearchCanRetryAndSubmitBeforeSuggestionsArrive() {
            let request = CityCompleter()
            let search = WeatherCitySearch { request }
            search.query = "Dhaka"
            search.completer(request, didFailWithError: CancellationError())
            #expect(search.failed)
            search.submit()
            #expect(!search.failed)
            search.completerDidUpdateResults(request)
            #expect(search.choice === request.suggestions.first)
            #expect(search.matches.isEmpty)
            search.query = "City"
            request.suggestions = []
            search.completerDidUpdateResults(request)
            #expect(search.failed)
            #expect(!search.busy)
        }

        @Test func weatherOnlyUsesHourlyForecastsForTheChosenPlace() throws {
            let data = Data(
                """
                {"properties":{"timeseries":[
                  {"time":"2026-12-16T12:00:00Z","data":{"instant":{"details":{"air_temperature":11.5}},
                   "next_1_hours":{"summary":{"symbol_code":"clearsky_night"}}}},
                  {"time":"2026-12-16T13:00:00Z","data":{"instant":{"details":{"air_temperature":12.5}}}}
                ]}}
                """.utf8)
            let hours = try WeatherService.hours(from: data)
            #expect(hours.count == 1)
            let hour = try #require(hours.first)
            #expect(hour.symbol == "moon.stars.fill")
            #expect(hour.celsius == 11.5)
            let place = WeatherPlace(
                city: "London", latitude: 51.50745, longitude: -0.12767, zone: "Europe/London")
            #expect(place.latitude == 51.507)
            let other = WeatherPlace(city: "Paris", latitude: 48.857, longitude: 2.352, zone: "Europe/Paris")
            let now = hour.date
            let forecast = WidgetForecast(
                place: place, hours: hours, fetched: now, nextRequest: now, lastModified: "stamp")
            #expect(forecast.remaining(at: now).count == 1)
            #expect(forecast.remaining(at: now + 3600).isEmpty)
            let refreshed = forecast.refreshed(at: now + 51, expires: nil, modified: nil)
            #expect(refreshed.remaining(at: now).isEmpty)
            #expect(refreshed.remaining(at: now + 51) == hours[...])
            #expect(forecast.refreshed(at: now, expires: nil, modified: nil).nextRequest == now + 10800)
            #expect(
                forecast.refreshed(at: now, expires: now + 14400, modified: nil).nextRequest == now + 14400)
            let old = forecast.refreshed(at: now - 21600, expires: nil, modified: nil)
            #expect(old.remaining(at: now).isEmpty)
            let invalid = WeatherPlace(city: "Paris", latitude: 291, longitude: 2.352, zone: "Europe/Paris")
            #expect(WeatherService.request(for: invalid, previous: nil) == nil)
            let request = try #require(WeatherService.request(for: place, previous: forecast))
            #expect(request.value(forHTTPHeaderField: "If-Modified-Since") == "stamp")
            #expect(
                WeatherService.request(for: other, previous: forecast)?.value(
                    forHTTPHeaderField: "If-Modified-Since") == nil)
        }

        @Test func systemSessionFollowsTheCurrentPlayerAndItsCapabilities() throws {
            let sample = """
                {"pid":21,"title":"Movement 1","artist":"Orchestra","identifier":"item-1",
                 "playing":true,"rate":1.5,"duration":300,"position":20,"commands":[24,3,2,1,0]}
                """
            let session = try JSONDecoder().decode(SystemMediaSession.self, from: Data(sample.utf8))
            let app = PlayerService.Player(bundleID: "example.Player", name: "Player")
            let start = Date(timeIntervalSince1970: 30)
            let track = try #require(session.track(for: app, at: start))
            #expect(track.target == .init(player: app, pid: 21))
            #expect(track.source == .system("item-1"))
            #expect(track.title == "Movement 1")
            #expect(track.artist == "Orchestra")
            #expect(track.commands == [.toggle])
            #expect(track.elapsed(at: start + 6) == 29)
        }

        @Test func liveAndPausedSystemSessionsHandlePartialMetadata() throws {
            let sample = """
                {"pid":12,"title":"Radio","artist":"","playing":false,"duration":null,"commands":[0,4,5]}
                """
            let session = try JSONDecoder().decode(SystemMediaSession.self, from: Data(sample.utf8))
            let app = PlayerService.Player(bundleID: "example.Radio", name: "Radio App")
            let track = try #require(session.track(for: app, at: .distantPast))
            #expect(track.commands == [.toggle, .next, .previous])
            #expect(track.artist == app.name)
            #expect(track.elapsed(at: .distantFuture) == 0)
            let blank = sample.replacingOccurrences(of: "Radio", with: "  ")
            let empty = try JSONDecoder().decode(SystemMediaSession.self, from: Data(blank.utf8))
            #expect(empty.track(for: app, at: .distantPast) == nil)
        }

        @Test func transportRechecksThePlayerAndRecordingButAllowsProgress() {
            func track(
                pid: Int32 = 1, title: String = "A", playing: Bool = true, position: Double = 0
            )
                -> PlayerService.Track
            {
                .init(
                    target: .init(player: .music, pid: pid), title: title, artist: "Music",
                    playing: playing, position: position, duration: 45, observed: .distantPast)
            }
            let original = track()
            #expect(original.matches(track(position: 5)))
            #expect(!original.matches(track(pid: 2)))
            #expect(!original.matches(track(title: "B")))
            #expect(!original.matches(track(playing: false)))
            var preview = original
            preview.source = .system("id")
            #expect(!original.matches(preview))
        }

        @Test func playbackRefreshWaitsForThePlayerToAcknowledgeTheToggle() async {
            func track(playing: Bool) -> PlayerService.Track {
                .init(
                    target: .init(player: .music, pid: 1), title: "Title", artist: "Artist",
                    playing: playing, position: 10, duration: 45, observed: .distantPast)
            }
            let playing = track(playing: true)
            let paused = track(playing: false)
            var reads = 0
            let result = await PlayerService.refresh(after: playing) {
                reads += 1
                return .track(reads == 1 ? playing : paused)
            }
            #expect(result == .track(paused))
            #expect(reads == 2)
            let resumed = await PlayerService.refresh(after: paused) {
                reads += 1
                return .track(playing)
            }
            #expect(resumed == .track(playing))
            #expect(reads == 3)
        }

        private func mediaItem(
            pid: Int32 = 21, identifier: String = "clip", artworkID: String? = "cover", playing: Bool = true
        ) -> PlayerService.State {
            let player = PlayerService.Player(bundleID: "example.browser", name: "Browser")
            return .track(
                .init(
                    target: .init(player: player, pid: pid), title: "Clip", artist: "Artist",
                    playing: playing, position: 12, duration: 60, observed: .distantPast,
                    source: .system(identifier), artworkID: artworkID))
        }

        private func artwork() throws -> CGImage {
            let context = try #require(
                CGContext(
                    data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            )
            return try #require(context.makeImage())
        }

        @Test func reopeningAndTogglingReuseTheSameCover() async throws {
            let cover = try artwork()
            let initial = PlayerService.Snapshot()
            #expect(initial.state == .loading)
            var snapshot = await initial.updating(to: mediaItem()) { _ in cover }
            snapshot.suspend(keepingArtwork: true)
            #expect(snapshot.state == mediaItem())
            #expect(snapshot.artwork === cover)
            var requests = 0
            for state in [mediaItem(), mediaItem(playing: false), mediaItem()] {
                snapshot = await snapshot.updating(to: state) { _ in
                    requests += 1
                    return nil
                }
                #expect(snapshot.state == state)
                #expect(snapshot.artwork === cover)
            }
            #expect(requests == 0)
        }

        @Test func hidingOrRemovingTheWidgetReleasesTheLastTrackAndArtwork() async throws {
            let cover = try artwork()
            var snapshot = await PlayerService.Snapshot().updating(to: mediaItem()) { _ in cover }
            snapshot.suspend(keepingArtwork: false)
            #expect(snapshot.state == .loading)
            #expect(snapshot.artwork == nil)
        }

        @Test func missingOrDelayedReplacementKeepsTheCoverUntilTheNewOneArrives() async throws {
            let original = try artwork()
            let replacement = try artwork()
            let current = await PlayerService.Snapshot().updating(to: mediaItem()) { _ in original }
            let paused = mediaItem(artworkID: nil, playing: false)
            let incomplete = await current.updating(to: paused) { _ in nil }
            #expect(incomplete.state == paused)
            #expect(incomplete.artwork === original)
            let resumed = mediaItem(artworkID: "new")
            let waiting = await incomplete.updating(to: resumed) { _ in nil }
            #expect(waiting.state == resumed)
            #expect(waiting.artwork === original)
            let updated = await waiting.updating(to: resumed) { _ in replacement }
            #expect(updated.artwork === replacement)
        }

        @Test func aDelayedFirstCoverGetsOneRetryForTheSameIdentifier() async throws {
            let cover = try artwork()
            let initial = await PlayerService.Snapshot().updating(to: mediaItem()) { _ in nil }
            #expect(initial.artwork == nil)
            let loaded = await initial.updating(to: mediaItem()) { _ in cover }
            #expect(loaded.artwork === cover)

            let missing = await initial.updating(to: mediaItem()) { _ in nil }
            let unchanged = await missing.updating(to: mediaItem()) { _ in
                Issue.record("A missing cover should not be requested on every poll")
                return nil
            }
            let changed = mediaItem(artworkID: "new")
            let waiting = await unchanged.updating(to: changed) { _ in nil }
            let updated = await waiting.updating(to: changed) { _ in cover }
            #expect(updated.artwork === cover)

            let noIdentifier = mediaItem(artworkID: nil)
            let unavailable = await initial.updating(to: noIdentifier) { _ in nil }
            _ = await unavailable.updating(to: noIdentifier) { _ in
                Issue.record("An item without an artwork identifier does not need a retry")
                return nil
            }
        }

        @Test func artworkNeverCrossesRecordingsPlayersOrAnIdleSession() async throws {
            let original = try artwork()
            let current = await PlayerService.Snapshot().updating(to: mediaItem()) { _ in original }
            for state in [mediaItem(identifier: "other"), mediaItem(pid: 22), .idle] {
                let next = await current.updating(to: state) { _ in nil }
                #expect(next.state == state)
                #expect(next.artwork == nil)
            }
        }

        @Test func trackProgressFreezesWhenPausedAndStopsAtDuration() {
            let date = Date(timeIntervalSince1970: 0)
            func track(playing: Bool) -> PlayerService.Track {
                .init(
                    target: .init(player: .music, pid: 1), title: "Title", artist: "Artist",
                    playing: playing, position: 10, duration: 45, observed: date)
            }
            #expect(track(playing: false).elapsed(at: date + 10) == 10)
            #expect(track(playing: true).elapsed(at: date + 10) == 20)
            #expect(track(playing: true).elapsed(at: date + 60) == 45)
        }

        @MainActor @Test func notesListExternalChangesWithoutTouchingTheEditor() async throws {
            let scratch = try ScratchDirectory()
            let folder = scratch.url.appending(path: "Notes")
            let repository = NotesRepository(notesDirectory: folder)
            let store = NotesStore(repository: repository)
            defer { store.stop() }
            let cold = WidgetCoordinator.NotesSource(store: store)
            #expect(await cold.list() == [])
            #expect(!FileManager.default.fileExists(atPath: folder.path))

            let first = try repository.create(title: "First")
            try #require(await store.start())
            let loaded = WidgetCoordinator.NotesSource(store: store)
            #expect(loaded.summaries?.map(\.id) == [first.id])
            try FileManager.default.moveItem(
                at: repository.fileURL(for: first.id), to: folder.appending(path: "Renamed.md"))
            _ = try repository.create(title: "Added")
            let notes = try #require(await loaded.list())
            #expect(notes.map(\.displayTitle).sorted() == ["Added", "Renamed"])
            #expect(store.activeID == first.id)
            #expect(store.summaries == loaded.summaries)

            try #require(await store.start())
            #expect(WidgetCoordinator.NotesSource(store: store) != loaded)
            store.updateSource("Unsaved")
            store.stop()
            _ = await WidgetCoordinator.NotesSource(store: store).list()
            #expect(store.isDirty)
            #expect(store.source == "Unsaved")
        }

        @MainActor @Test func usagePausePreservesOnlyTheLastReadingUntilAccountChange() {
            let monitor = PlanUsageMonitor()
            monitor.providers = { [.chatGPT] }
            monitor.start()
            let sample = PlanUsage(plan: "Pro", windows: [], resetCredit: nil)
            monitor.apply(sample, for: .chatGPT, startedAt: .now)
            monitor.stop(keepingReadings: true)
            #expect(!monitor.isRunning)
            #expect(monitor.usage[.chatGPT] == sample)
            monitor.drop(.chatGPT)
            #expect(monitor.entries.isEmpty)
        }
    }
}
