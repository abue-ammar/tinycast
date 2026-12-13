import AppKit

@MainActor
final class ExtensionColorSampler {
    enum Selection: Codable, Sendable {
        case color(String)
        case cancelled
        case unavailable
    }

    typealias Link = ProcessLink<Never, Selection>
    private let spawn: () throws -> Link
    private var isSampling = false

    init(spawn: @escaping () throws -> Link = { try Link.spawn(.colorSampler) }) {
        self.spawn = spawn
    }

    func sample() async throws -> String? {
        try Task.checkCancellation()
        guard !isSampling else {
            throw ExtensionWire.HostCallError.failure(message: "A color sample is already in progress.")
        }
        // AppKit retains its sampler and exposes no dismissal API. Ending this role releases its UI.
        let link = try spawn()
        isSampling = true
        defer {
            link.terminate()
            isSampling = false
        }
        let (selections, continuation) = AsyncStream<Selection>.makeStream()
        link.onReceive = { message, _ in continuation.yield(message) }
        link.onClose = { _ in continuation.finish() }
        link.start()
        for await selection in selections {
            try Task.checkCancellation()
            switch selection {
            case .color(let hex): return hex
            case .cancelled: return nil
            case .unavailable:
                throw ExtensionWire.HostCallError.failure(
                    message: "The color could not be converted to sRGB.")
            }
        }
        try Task.checkCancellation()
        throw ExtensionWire.HostCallError.failure(message: "The color sampler closed unexpectedly.")
    }

    static func run() {
        guard let link = ProcessLink<Selection, Never>.standardIO() else { return }
        link.onClose = { _ in exit(0) }
        link.start()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        NSColorSampler().show { color in
            MainActor.assumeIsolated {
                guard let color else { return link.send(.cancelled) }
                link.send(hex(color).map(Selection.color) ?? .unavailable)
            }
        }
        app.run()
    }

    static func hex(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ component: CGFloat) -> Int { Int((min(1, max(0, component)) * 255).rounded()) }
        return String(
            format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent)
        )
    }
}
