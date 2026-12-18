import CalculatorEngine
import Foundation

struct FlightRoute: Decodable, Sendable {
    enum Phase: String, Sendable {
        case scheduled, boarding, gateClosed, delayed, inFlight, landed, cancelled, unknown

        var title: String {
            switch self {
            case .scheduled: String(localized: "Scheduled")
            case .boarding: String(localized: "Boarding")
            case .gateClosed: String(localized: "Gate Closed")
            case .delayed: String(localized: "Delayed")
            case .inFlight: String(localized: "In Flight")
            case .landed: String(localized: "Landed")
            case .cancelled: String(localized: "Cancelled")
            case .unknown: String(localized: "Status unavailable")
            }
        }

        var beforeDeparture: Bool {
            switch self {
            case .scheduled, .boarding, .gateClosed, .delayed: true
            case .inFlight, .landed, .cancelled, .unknown: false
            }
        }
    }

    struct Location: Decodable, Sendable {
        let latitude: Double
        let longitude: Double
        var trackDegrees: Double?

        var isValid: Bool {
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
    }

    struct Airport: Decodable, Sendable {
        var iata: String?
        var icao: String?
        var name: String?
        var timeZone: String?
        var terminal: String?
        var gate: String?
        var location: Location?

        var code: String {
            [iata, icao].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
        }

        var zone: TimeZone? { timeZone.flatMap(TimeZone.init(identifier:)) }
        var gateLabel: String? { gate.map { String(localized: "Gate \($0)") } }
        var terminalLabel: String? { terminal.map { String(localized: "Terminal \($0)") } }

        var facilities: String? {
            let labels = [gateLabel, terminalLabel].compactMap { $0 }
            return labels.isEmpty ? nil : labels.joined(separator: " · ")
        }

        func clock(_ date: Date, now: Date, calendar: Calendar) -> String {
            var local = calendar
            local.timeZone = zone ?? .gmt
            let today = local.isDate(date, inSameDayAs: now)
            let template = (today ? "" : "EEE") + "jmm" + (zone == nil ? "z" : "")
            return CalcDateFormatters.string(
                from: date, calendar: local, zone: local.timeZone, template: template)
        }

        func timestamp(_ date: Date, calendar: Calendar) -> String {
            CalcDateFormatters.string(
                from: date, calendar: calendar, zone: zone ?? .gmt, template: "EEEMMMdyyyyjmmz")
        }
    }

    struct Aircraft: Decodable, Sendable {
        let model: String?
        let registration: String?

        var title: String {
            [model, registration].compactMap { $0 }.joined(separator: " · ")
        }
    }

    var designator: String?
    var status: String?
    let origin: Airport
    let destination: Airport
    var scheduledDeparture: Date?
    var revisedDeparture: Date?
    var scheduledArrival: Date?
    var revisedArrival: Date?
    var aircraft: Aircraft?
    var distanceKm: Double?
    var position: Location?
    var retrievedAt: Date?

    var phase: Phase { status.flatMap(Phase.init(rawValue:)) ?? .unknown }
    var departure: Date? { revisedDeparture ?? scheduledDeparture }
    var arrival: Date? { revisedArrival ?? scheduledArrival }

    func flightCode(fallback: FlightNumber) -> String {
        designator.flatMap(FlightNumber.init(rawValue:))?.rawValue ?? fallback.rawValue
    }

    var duration: TimeInterval? {
        guard let departure, let arrival, arrival > departure else { return nil }
        return arrival.timeIntervalSince(departure)
    }

    func progress(at now: Date) -> Double? {
        guard phase == .inFlight, let departure, let duration else { return nil }
        return min(1, max(0, now.timeIntervalSince(departure) / duration))
    }

    var delay: TimeInterval? {
        let interval: TimeInterval
        if phase == .landed, let revisedArrival, let scheduledArrival {
            interval = revisedArrival.timeIntervalSince(scheduledArrival)
        } else if [.inFlight, .delayed, .landed].contains(phase),
            let revisedDeparture, let scheduledDeparture
        {
            interval = revisedDeparture.timeIntervalSince(scheduledDeparture)
        } else {
            return nil
        }
        return interval >= 60 ? interval : nil
    }

    static func durationText(_ interval: TimeInterval, locale: Locale) -> String {
        let style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes], width: .narrow)
            .locale(locale)
        return Duration.seconds(max(60, interval)).formatted(style)
    }
}
