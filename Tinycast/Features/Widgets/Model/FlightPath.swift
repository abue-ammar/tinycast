import Foundation
import simd

struct FlightPath: Sendable {
    typealias Location = FlightRoute.Location

    let origin: Location
    let destination: Location
    let plane: Location?
    let estimated: Bool

    init?(route: FlightRoute, at now: Date) {
        guard let start = route.origin.location, start.isValid,
            let end = route.destination.location, end.isValid
        else { return nil }
        origin = start
        destination = end
        if route.phase == .inFlight, let position = route.position, position.isValid {
            plane = position
            estimated = false
        } else if let progress = route.progress(at: now) {
            plane = start.interpolated(to: end, fraction: progress)
            estimated = true
        } else {
            plane = nil
            estimated = false
        }
    }

    var heading: Double {
        if let track = plane?.trackDegrees, (0...360).contains(track) { return track }
        let start = plane ?? origin
        let lat = start.latitude * .pi / 180
        let end = destination.latitude * .pi / 180
        let delta = (destination.longitude - start.longitude) * .pi / 180
        let east = sin(delta) * cos(end)
        let north = cos(lat) * sin(end) - sin(lat) * cos(end) * cos(delta)
        return atan2(east, north) * 180 / .pi
    }
}

private extension FlightRoute.Location {
    var direction: SIMD3<Double> {
        let lat = latitude * .pi / 180
        let lon = longitude * .pi / 180
        return SIMD3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
    }

    func interpolated(to other: Self, fraction: Double) -> Self {
        // Interpolate on the globe so a Pacific crossing stays on the short arc.
        let start = direction
        let rotation = simd_quatd(from: start, to: other.direction)
        let point = simd_slerp(simd_quatd(real: 1, imag: .zero), rotation, fraction).act(start)
        return Self(
            latitude: atan2(point.z, hypot(point.x, point.y)) * 180 / .pi,
            longitude: atan2(point.y, point.x) * 180 / .pi)
    }
}
