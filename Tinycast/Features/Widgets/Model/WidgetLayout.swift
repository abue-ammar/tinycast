import Foundation

enum LauncherWidget: RawRepresentable, Identifiable, Hashable, Sendable, Codable {
    case weather, flightTracker, agenda, worldClocks, notes, aiUsage, chatSessions, nowPlaying, network,
        memory, cpu
    case extensionCommand(ExtensionCommandID)

    static let builtIns: [Self] = [
        .weather, .flightTracker, .agenda, .worldClocks, .notes, .aiUsage, .chatSessions,
        .nowPlaying, .network, .memory, .cpu
    ]

    var id: Self { self }

    init?(rawValue: String) {
        if let builtIn = Self.builtIns.first(where: { $0.rawValue == rawValue }) {
            self = builtIn
        } else if let id = ExtensionCommandID(entryID: rawValue),
            [id.extensionID, id.command].allSatisfy({ $0.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil })
        {
            self = .extensionCommand(id)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .weather: "weather"
        case .flightTracker: "flightTracker"
        case .agenda: "agenda"
        case .worldClocks: "worldClocks"
        case .notes: "notes"
        case .aiUsage: "aiUsage"
        case .chatSessions: "chatSessions"
        case .nowPlaying: "nowPlaying"
        case .network: "network"
        case .memory: "memory"
        case .cpu: "cpu"
        case .extensionCommand(let id): id.entryID
        }
    }

    var isGraph: Bool {
        switch self {
        case .network, .memory, .cpu: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .weather: String(localized: "Weather")
        case .flightTracker: String(localized: "Flight Tracker")
        case .agenda: String(localized: "Agenda")
        case .worldClocks: String(localized: "World Clocks")
        case .notes: String(localized: "Notes")
        case .aiUsage: String(localized: "AI Usage")
        case .chatSessions: String(localized: "AI Chat Sessions")
        case .nowPlaying: String(localized: "Now Playing")
        case .network: String(localized: "Network")
        case .memory: String(localized: "Memory Usage")
        case .cpu: String(localized: "CPU Usage")
        case .extensionCommand(let id): id.path
        }
    }
}

struct WidgetLayout: Codable, Equatable, Sendable {
    struct Slot: Codable, Equatable, Sendable, Identifiable {
        let kind: LauncherWidget
        var span: Int
        var id: LauncherWidget { kind }
    }

    static let limit = 4
    static let zoneLimit = 12
    private(set) var slots: [Slot] = []
    var hidden = false
    var hideTitles = false
    var zones = ["Europe/London", "Asia/Tokyo", "America/New_York"]

    var visible: [Slot] { hidden ? [] : slots }

    func availableWidgets(_ available: (ExtensionCommandID) -> Bool) -> Self {
        var layout = self
        for slot in slots {
            guard case .extensionCommand(let id) = slot.kind, !available(id) else { continue }
            layout.remove(slot.kind)
        }
        return layout
    }

    static func valid(_ layout: Self) -> Bool {
        let slots = layout.slots
        return slots.count <= limit && Set(slots.map(\.kind)).count == slots.count
            && slots.allSatisfy { [3, 4, 6, 8, 9, 12].contains($0.span) }
            && (slots.isEmpty || slots.reduce(0) { $0 + $1.span } == 12)
            && (1...zoneLimit).contains(layout.zones.count)
            && Set(layout.zones).count == layout.zones.count
            && layout.zones.allSatisfy { TimeZone(identifier: $0) != nil }
    }

    func index(of kind: LauncherWidget) -> Int? {
        slots.firstIndex { $0.kind == kind }
    }

    mutating func add(_ kind: LauncherWidget, replacing previous: LauncherWidget? = nil) {
        guard index(of: kind) == nil else { return }
        if let previous {
            guard let i = index(of: previous) else { return }
            slots[i] = Slot(kind: kind, span: slots[i].span)
        } else {
            guard slots.count < Self.limit else { return }
            slots.append(Slot(kind: kind, span: 12))
            equalize()
        }
        hidden = false
    }

    mutating func remove(_ kind: LauncherWidget) {
        guard let i = index(of: kind) else { return }
        slots.remove(at: i)
        equalize()
        if slots.isEmpty { hidden = false }
    }

    private mutating func equalize() {
        for i in slots.indices { slots[i].span = 12 / slots.count }
    }

    mutating func move(_ kind: LauncherWidget, to destination: Int) {
        guard let i = index(of: kind), slots.indices.contains(destination) else { return }
        let slot = slots.remove(at: i)
        slots.insert(slot, at: destination)
    }

    var sizes: [Int] {
        switch slots.count {
        case 2: [3, 4, 6, 8, 9]
        case 3: [3, 4, 6]
        default: []
        }
    }

    func size(for kind: LauncherWidget, step: Int) -> Int? {
        guard let slot = index(of: kind), let current = sizes.firstIndex(of: slots[slot].span),
            sizes.indices.contains(current + step)
        else { return nil }
        return sizes[current + step]
    }

    mutating func resize(_ kind: LauncherWidget, to span: Int) {
        guard let i = index(of: kind), sizes.contains(span), slots[i].span != span else { return }
        if slots.count == 2 {
            slots[i].span = span
            slots[1 - i].span = 12 - span
        } else if span == 4 {
            equalize()
        } else {
            let wide = span == 6 ? i : (i + 1) % 3
            for j in slots.indices { slots[j].span = j == wide ? 6 : 3 }
        }
    }

    func adjacent(to kind: LauncherWidget, by delta: Int) -> LauncherWidget? {
        guard let i = index(of: kind) else { return slots.first?.kind }
        return slots[min(max(i + delta, 0), slots.count - 1)].kind
    }
}

extension WidgetLayout: SettingsFileValue {
    init?(settingsJSON json: SettingsFileJSON) {
        guard let items = json["cards"]?.items, items.count <= Self.limit,
            let hidden = json["hidden"]?.bool, let hideTitles = json["hideTitles"]?.bool,
            let zones = json["zones"].flatMap([String].init(settingsJSON:))
        else { return nil }
        self.init()
        for item in items {
            guard let key = item["id"]?.string, let kind = LauncherWidget(rawValue: key),
                let width = item["span"]?.int
            else { return nil }
            slots.append(Slot(kind: kind, span: width))
        }
        self.hidden = hidden
        self.hideTitles = hideTitles
        self.zones = zones
        guard Self.valid(self) else { return nil }
    }

    var settingsJSON: SettingsFileJSON {
        .object([
            "cards": .array(
                slots.map { .object(["id": .string($0.kind.rawValue), "span": $0.span.settingsJSON]) }),
            "hidden": hidden.settingsJSON, "hideTitles": hideTitles.settingsJSON,
            "zones": zones.settingsJSON
        ])
    }
}
