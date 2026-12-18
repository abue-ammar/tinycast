import MapKit
import SwiftUI

struct FlightMap: View {
    @Environment(\.metrics) private var metrics
    let path: FlightPath
    let flight: FlightSummary

    var body: some View {
        let coordinates = [path.origin, path.plane, path.destination].compactMap { $0?.coordinate }
        Map(initialPosition: .automatic, interactionModes: []) {
            MapPolyline(coordinates: coordinates, contourStyle: .geodesic)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5]))
            Annotation(flight.origin, coordinate: path.origin.coordinate) {
                airport(flight.origin)
            }.annotationTitles(.hidden)
            Annotation(flight.destination, coordinate: path.destination.coordinate) {
                airport(flight.destination)
            }.annotationTitles(.hidden)
            if let plane = path.plane {
                Annotation(flight.number, coordinate: plane.coordinate) {
                    SymbolImage(name: "airplane", size: metrics.scaled(18))
                        .rotationEffect(.degrees(path.heading - 90))
                        .foregroundStyle(.white)
                        .padding(metrics.spacing.sm)
                        .background(Color.accentColor, in: Circle())
                }.annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .overlay(alignment: .topLeading) {
            if path.estimated {
                Text("Estimated position")
                    .font(metrics.typography.keyCap)
                    .padding(.horizontal, metrics.spacing.md)
                    .padding(.vertical, metrics.spacing.xs)
                    .background(.regularMaterial, in: Capsule())
                    .padding(metrics.spacing.lg)
            }
        }
    }

    private func airport(_ code: String) -> some View {
        Text(code)
            .font(metrics.typography.disclosure)
            .padding(.horizontal, metrics.spacing.md)
            .padding(.vertical, metrics.spacing.xs)
            .background(.thickMaterial, in: Capsule())
    }
}

private extension FlightRoute.Location {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
