import Foundation

struct WeatherPlace: Equatable, Codable, Sendable {
    let city: String
    let latitude: Double
    let longitude: Double
    let zone: String

    var isValid: Bool {
        !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (-90...90).contains(latitude) && (-180...180).contains(longitude)
            && TimeZone(identifier: zone) != nil
    }

    init(city: String, latitude: Double, longitude: Double, zone: String) {
        self.city = city
        self.latitude = (latitude * 1000).rounded() / 1000
        self.longitude = (longitude * 1000).rounded() / 1000
        self.zone = zone
    }
}

struct WidgetForecast: Equatable, Codable, Sendable {
    struct Hour: Equatable, Codable, Identifiable, Sendable {
        let date: Date
        let celsius: Double
        let condition: String

        var id: Date { date }
        var symbol: String {
            let night = condition.hasSuffix("_night")
            if condition.contains("thunder") { return "cloud.bolt.rain.fill" }
            if condition.contains("snow") { return "cloud.snow.fill" }
            if condition.contains("sleet") { return "cloud.sleet.fill" }
            if condition.contains("rain") { return "cloud.rain.fill" }
            if condition.contains("fog") { return "cloud.fog.fill" }
            if condition.hasPrefix("clearsky") { return night ? "moon.stars.fill" : "sun.max.fill" }
            if condition == "cloudy" { return "cloud.fill" }
            return night ? "cloud.moon.fill" : "cloud.sun.fill"
        }
    }

    let place: WeatherPlace
    let hours: [Hour]
    let fetched: Date
    let nextRequest: Date
    let lastModified: String?

    func remaining(at now: Date) -> ArraySlice<Hour> {
        guard fetched <= now, now.timeIntervalSince(fetched) < 6 * 3600 else { return [] }
        return hours.drop { $0.date.addingTimeInterval(3600) <= now }
    }

    func refreshed(at now: Date, expires: Date?, modified: String?) -> Self {
        Self(
            place: place, hours: hours, fetched: now,
            nextRequest: max(now.addingTimeInterval(3 * 3600), expires ?? now),
            lastModified: modified ?? lastModified)
    }
}
