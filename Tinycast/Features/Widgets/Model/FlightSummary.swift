import Foundation

struct FlightSummary {
    let number: String
    let origin: String
    let destination: String
    let phase: FlightRoute.Phase
    let status: String
    let detail: String?
    let extra: String?
    let delay: String?
    let departure: String?
    let arrival: String?
    let progress: Double?
    let remaining: String?
    let location: String?
    let gate: String?

    init(route: FlightRoute, number: FlightNumber, now: Date, calendar: Calendar, locale: Locale) {
        self.number = route.flightCode(fallback: number)
        origin = route.origin.code
        destination = route.destination.code
        phase = route.phase
        let departing = route.departure.map { route.origin.clock($0, now: now, calendar: calendar) }
        let arriving = route.arrival.map { route.destination.clock($0, now: now, calendar: calendar) }
        departure = departing.map { String(localized: "Dep \($0)") }
        arrival = arriving.map {
            route.phase == .inFlight ? String(localized: "ETA \($0)") : String(localized: "Arr \($0)")
        }
        let airport = phase == .inFlight || phase == .landed ? route.destination : route.origin
        location = airport.facilities
        gate = phase == .boarding || phase == .scheduled ? airport.gateLabel : nil
        delay = route.delay.map { "+" + FlightRoute.durationText($0, locale: locale) }
        progress = route.progress(at: now)
        if progress != nil, let arrival = route.arrival, arrival > now {
            let time = FlightRoute.durationText(arrival.timeIntervalSince(now), locale: locale)
            remaining = String(localized: "\(time) left")
        } else {
            remaining = nil
        }
        switch phase {
        case .scheduled:
            status = departing.map { String(localized: "Departs \($0)") } ?? phase.title
            detail = location
            extra = nil
        case .boarding:
            status = phase.title
            detail = location ?? departure
            extra = location == nil ? nil : departure
        case .gateClosed:
            status = airport.gate.map { String(localized: "Gate \($0) closed") } ?? phase.title
            detail = airport.terminalLabel
            extra = departure
        case .delayed:
            status = phase.title
            detail = departure
            extra = location
        case .inFlight:
            status = phase.title
            detail = arrival
            extra = location
        case .landed:
            if route.revisedArrival != nil, let arriving {
                status = String(localized: "Landed \(arriving)")
                detail = nil
                extra = location
            } else {
                status = phase.title
                detail = location
                extra = nil
            }
        case .cancelled:
            status = phase.title
            detail = String(localized: "Check airline")
            extra = nil
        case .unknown:
            status = departing.map { String(localized: "Departure \($0)") } ?? arrival ?? phase.title
            detail = departing == nil ? location : arrival ?? location
            extra = nil
        }
    }

    var description: String {
        var parts = [number, "\(origin) → \(destination)", phase.title]
        parts += [departure, arrival, location, remaining, delay].compactMap { $0 }
        return parts.joined(separator: " · ")
    }
}
