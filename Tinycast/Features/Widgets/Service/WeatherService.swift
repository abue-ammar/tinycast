import Foundation

enum WeatherService {
    static let attribution = "https://api.met.no/weatherapi/locationforecast/2.0/documentation"

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    private struct Response: Decodable {
        struct Properties: Decodable {
            let timeseries: [Step]
        }

        struct Step: Decodable {
            struct Values: Decodable {
                struct Instant: Decodable {
                    struct Details: Decodable { let airTemperature: Double }
                    let details: Details
                }
                struct Period: Decodable {
                    struct Summary: Decodable { let symbolCode: String }
                    let summary: Summary
                }

                let instant: Instant
                let next1Hours: Period?
            }

            let time: Date
            let data: Values
        }

        let properties: Properties
    }

    static func hours(from data: Data) throws -> [WidgetForecast.Hour] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let response = try decoder.decode(Response.self, from: data)
        return response.properties.timeseries.compactMap { step in
            guard let code = step.data.next1Hours?.summary.symbolCode else { return nil }
            return WidgetForecast.Hour(
                date: step.time,
                celsius: step.data.instant.details.airTemperature, condition: code)
        }
    }

    static func request(for place: WeatherPlace, previous: WidgetForecast?) -> URLRequest? {
        guard place.isValid else { return nil }
        var parts = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/compact")
        parts?.queryItems = [
            URLQueryItem(name: "lat", value: String(place.latitude)),
            URLQueryItem(name: "lon", value: String(place.longitude))
        ]
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        let version =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
        request.setValue(
            "Tinycast/\(version) https://github.com/abue-ammar/tinycast", forHTTPHeaderField: "User-Agent")
        if previous?.place == place {
            request.setValue(previous?.lastModified, forHTTPHeaderField: "If-Modified-Since")
        }
        return request
    }

    @concurrent
    static func cacheFile() async -> URL {
        AppPaths.caches().appending(path: "WidgetForecast.json")
    }

    @concurrent
    static func cached(for place: WeatherPlace, file: URL) async -> WidgetForecast? {
        guard let data = try? Data(contentsOf: file),
            let snapshot = try? JSONDecoder().decode(WidgetForecast.self, from: data),
            snapshot.place == place
        else { return nil }
        return snapshot
    }

    @concurrent
    static func refresh(
        _ place: WeatherPlace, previous: WidgetForecast?, file: URL
    ) async throws -> WidgetForecast {
        guard let request = request(for: place, previous: previous) else { throw URLError(.badURL) }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let now = Date()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        let expires = http.value(forHTTPHeaderField: "Expires").flatMap(format.date)
        let modified = http.value(forHTTPHeaderField: "Last-Modified")
        let source: WidgetForecast
        if http.statusCode == 304, let previous, previous.place == place {
            source = previous
        } else {
            guard (200...203).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            source = WidgetForecast(
                place: place, hours: try hours(from: data), fetched: now,
                nextRequest: now, lastModified: nil)
        }
        let result = source.refreshed(at: now, expires: expires, modified: modified)
        guard !result.remaining(at: now).isEmpty else { throw URLError(.cannotParseResponse) }
        try Task.checkCancellation()
        if let bytes = try? JSONEncoder().encode(result) {
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? bytes.write(to: file, options: .atomic)
        }
        return result
    }
}
