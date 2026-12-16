import MapKit
import SwiftUI

struct WeatherSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var search: String?
    @State private var matches: [MKMapItem] = []
    @State private var failed = false

    var body: some View {
        Section {
            if let place = settings.weatherPlace {
                LabeledContent(place.city) {
                    Button("Remove") {
                        settings.weatherPlace = nil
                        query = ""
                    }
                }
            }
            HStack {
                TextField("City", text: $query)
                    .onSubmit(submit)
                if search != nil { ProgressView().controlSize(.small) }
                Button("Search", action: submit)
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || search != nil)
            }
            if failed {
                Text("Couldn’t find a city. Try a city and country.")
                    .foregroundStyle(.secondary)
            }
            ForEach(matches, id: \.self) { item in
                Button {
                    choose(item)
                } label: {
                    Text(
                        item.addressRepresentations?.cityWithContext ?? item.address?.fullAddress ?? item.name
                            ?? query)
                }
            }
        } header: {
            Text("Weather")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    "Apple Maps looks up the city you enter."
                )
                Text("MET Norway receives the chosen coordinates and your IP address.")
                Text(
                    "Rounded forecasts from [MET Norway](https://api.met.no/weatherapi/locationforecast/2.0/documentation) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)"
                )
            }
        }
        .onChange(of: query) {
            if query.trimmingCharacters(in: .whitespacesAndNewlines) != search {
                search = nil
                matches = []
                failed = false
            }
        }
        .task(id: search) {
            guard let search else { return }
            let request = MKGeocodingRequest(addressString: search)
            let items = (try? await request?.mapItems) ?? []
            guard !Task.isCancelled, self.search == search else { return }
            matches = Array(items.filter { $0.timeZone != nil }.prefix(5))
            failed = matches.isEmpty
            self.search = nil
        }
    }

    private func submit() {
        let city = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else { return }
        failed = false
        matches = []
        search = city
    }

    private func choose(_ item: MKMapItem) {
        guard let zone = item.timeZone else { return }
        let point = item.location.coordinate
        let city = item.addressRepresentations?.cityName ?? item.name ?? query
        settings.weatherPlace = WeatherPlace(
            city: city, latitude: point.latitude, longitude: point.longitude, zone: zone.identifier)
        matches = []
        query = ""
    }
}
