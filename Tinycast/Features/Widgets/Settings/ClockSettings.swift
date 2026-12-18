import CalculatorEngine
import SwiftUI

struct ClockSettings: View {
    @Environment(AppSettings.self) private var settings
    private var zones: [String] { settings.widgetLayout.zones }
    private static let regions = Dictionary(grouping: TimeZone.knownTimeZoneIdentifiers) {
        String($0.prefix(while: { $0 != "/" }))
    }

    var body: some View {
        Section("World Clocks") {
            ForEach(zones, id: \.self) { id in
                if let zone = TimeZone(identifier: id), let index = zones.firstIndex(of: id) {
                    HStack {
                        Text(CalcTimeZone.label(for: zone))
                        Text(zone.identifier).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            settings.widgetLayout.zones.swapAt(index, index - 1)
                        } label: {
                            Label("Move Up", systemImage: "chevron.up")
                        }
                        .disabled(index == 0)
                        Button {
                            settings.widgetLayout.zones.swapAt(index, index + 1)
                        } label: {
                            Label("Move Down", systemImage: "chevron.down")
                        }
                        .disabled(index + 1 == zones.count)
                        Button {
                            settings.widgetLayout.zones.removeAll { $0 == id }
                        } label: {
                            Label("Remove", systemImage: "minus.circle")
                        }
                        .disabled(zones.count == 1)
                    }
                    .labelStyle(.iconOnly)
                }
            }
            if zones.count < WidgetLayout.zoneLimit {
                Menu("Add Clock") {
                    ForEach(Self.regions.keys.sorted(), id: \.self) { region in
                        Menu(region) {
                            ForEach(Self.regions[region] ?? [], id: \.self) { id in
                                if let zone = TimeZone(identifier: id) {
                                    Button(CalcTimeZone.label(for: zone)) {
                                        guard !zones.contains(id), zones.count < WidgetLayout.zoneLimit else {
                                            return
                                        }
                                        settings.widgetLayout.zones.append(id)
                                    }
                                    .disabled(zones.contains(id))
                                }
                            }
                        }
                    }
                }
                .fixedSize()
            }
        }
    }
}
