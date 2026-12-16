import Foundation

struct WidgetCounters: Sendable {
    struct CPU: Sendable {
        let user: UInt32
        let system: UInt32
        let idle: UInt32
        let nice: UInt32

        func usage(since old: CPU) -> WidgetMetrics.CPU? {
            let user = Double(user &- old.user) + Double(nice &- old.nice)
            let system = Double(system &- old.system)
            let total = user + system + Double(idle &- old.idle)
            guard total > 0 else { return nil }
            return WidgetMetrics.CPU(user: user / total, system: system / total)
        }
    }

    struct Link: Sendable {
        let received: UInt64
        let sent: UInt64
    }

    let time: ContinuousClock.Instant
    var cpu: CPU?
    var memory: WidgetMetrics.Memory?
    var links: [UInt16: Link]?

    func rates(since old: Self, seconds: Double) -> WidgetMetrics.Rates? {
        guard seconds > 0, let links, let previous = old.links else { return nil }
        var bytesIn = 0.0
        var bytesOut = 0.0
        var measured = false
        for (id, link) in links {
            guard let last = previous[id], link.received >= last.received, link.sent >= last.sent else {
                continue
            }
            measured = true
            bytesIn += Double(link.received - last.received)
            bytesOut += Double(link.sent - last.sent)
        }
        guard measured else { return nil }
        return WidgetMetrics.Rates(down: bytesIn / seconds, up: bytesOut / seconds)
    }
}

struct WidgetMetrics: Sendable {
    struct CPU: Sendable {
        let user: Double
        let system: Double
        var total: Double { user + system }
    }

    struct Memory: Sendable {
        let used: UInt64
        let total: UInt64
        var fraction: Double { Double(used) / Double(total) }
    }

    struct Rates: Sendable {
        let down: Double
        let up: Double
    }

    let time: ContinuousClock.Instant
    fileprivate(set) var cpu: CPU?
    fileprivate(set) var memory: Memory?
    fileprivate(set) var rates: Rates?
    let startsSegment: Bool

    init(_ current: WidgetCounters, since old: WidgetCounters?) {
        time = current.time
        memory = current.memory
        if let old, time > old.time, old.time.duration(to: time) < .seconds(3) {
            startsSegment = false
            cpu = old.cpu.flatMap { current.cpu?.usage(since: $0) }
            rates = current.rates(since: old, seconds: old.time.duration(to: time) / .seconds(1))
        } else {
            startsSegment = true
            cpu = nil
            rates = nil
        }
    }
}

struct WidgetHistory: Sendable {
    static let seconds = 60
    private(set) var points: [WidgetMetrics] = []

    mutating func retain(_ kinds: Set<LauncherWidget>) {
        if !kinds.contains(where: \.isGraph) {
            points = []
            return
        }
        for index in points.indices {
            if !kinds.contains(.cpu) { points[index].cpu = nil }
            if !kinds.contains(.memory) { points[index].memory = nil }
            if !kinds.contains(.network) { points[index].rates = nil }
        }
    }

    mutating func append(_ sample: WidgetMetrics) {
        let start = sample.time - .seconds(Self.seconds)
        points.removeAll { $0.time < start }
        points.append(sample)
        if points.count > Self.seconds + 1 { points.removeFirst() }
    }
}
