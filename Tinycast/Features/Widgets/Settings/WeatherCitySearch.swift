import MapKit
import Observation

@MainActor
@Observable
final class WeatherCitySearch: NSObject, @MainActor MKLocalSearchCompleterDelegate {
    var query = "" {
        didSet {
            if oldValue != query { search() }
        }
    }
    private(set) var matches: [MKLocalSearchCompletion] = []
    private(set) var choice: MKLocalSearchCompletion?
    private(set) var failed = false
    var highlight = 0
    private var completer: MKLocalSearchCompleter?
    @ObservationIgnored private var submitWhenReady = false

    private let makeCompleter: () -> MKLocalSearchCompleter

    init(makeCompleter: @escaping () -> MKLocalSearchCompleter = { MKLocalSearchCompleter() }) {
        self.makeCompleter = makeCompleter
    }

    var busy: Bool { completer != nil || choice != nil }

    private func search() {
        completer?.cancel()
        completer = nil
        matches = []
        choice = nil
        highlight = 0
        failed = false
        submitWhenReady = false
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let request = makeCompleter()
        request.resultTypes = .address
        // Some cities, including London and Tokyo, are administrative areas in Maps.
        request.addressFilter = MKAddressFilter(including: [
            .locality, .administrativeArea, .subAdministrativeArea
        ])
        request.delegate = self
        completer = request
        request.queryFragment = text
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard self.completer === completer else { return }
        self.completer = nil
        matches = Array(completer.results.prefix(5))
        failed = matches.isEmpty
        if submitWhenReady { choose(0) }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        guard self.completer === completer else { return }
        self.completer = nil
        failed = true
    }

    func move(by delta: Int) -> Bool {
        guard !matches.isEmpty else { return false }
        highlight = min(matches.count - 1, max(0, highlight + delta))
        return true
    }

    func submit() {
        if failed {
            search()
        }
        if completer != nil {
            submitWhenReady = true
        } else {
            choose(highlight)
        }
    }

    func choose(_ index: Int) {
        guard matches.indices.contains(index) else { return }
        choice = matches[index]
        matches = []
    }

    func resolve() async -> WeatherPlace? {
        guard let choice else { return nil }
        let search = MKLocalSearch(request: .init(completion: choice))
        let response = try? await search.start()
        guard !Task.isCancelled, self.choice === choice else { return nil }
        guard let item = response?.mapItems.first, let zone = item.timeZone else {
            self.choice = nil
            failed = true
            return nil
        }
        let point = item.location.coordinate
        // The resolved point can name a district instead of the city the user picked.
        return WeatherPlace(
            city: choice.title,
            latitude: point.latitude, longitude: point.longitude, zone: zone.identifier)
    }
}
